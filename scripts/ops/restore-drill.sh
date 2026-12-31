#!/usr/bin/env bash
# Prove that small backups can be restored, and record it in the ledger.
#   namespace  back a ConfigMap up to R2 with Velero, delete it, restore it
#   snapshot   take a Ceph volume snapshot and read it back from a new volume
# Each drill uses its own scratch namespace and deletes it at the end.
# usage: restore-drill.sh namespace|snapshot...
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LEDGER="$ROOT_DIR/docs/runbooks/restore-drill-evidence.json"
STAMP="$(date +%Y%m%d%H%M%S)"
RESULTS="$(mktemp -d)"
trap 'rm -rf "$RESULTS"' EXIT

fail() {
	echo "[FAIL] $1" >&2
	exit 1
}

# wait_phase RESOURCE: wait for a Velero object to finish, and require success.
wait_phase() {
	local phase=""
	for _ in $(seq 100); do
		phase="$(kubectl -n velero get "$1" -o jsonpath='{.status.phase}')"
		case "$phase" in
		Completed) return ;;
		*Failed*) break ;;
		esac
		sleep 3
	done
	fail "$1 phase is ${phase:-empty}"
}

drill_namespace() {
	local ns="drill-namespace-$STAMP" backup="manual-smoke-$STAMP" value
	# shellcheck disable=SC2064 # The name must be fixed now.
	trap "kubectl delete namespace $ns --ignore-not-found --wait=false" EXIT
	kubectl create namespace "$ns"
	kubectl -n "$ns" create configmap restore-check --from-literal=message="$STAMP"
	kubectl create -f - <<-YAML
		apiVersion: velero.io/v1
		kind: Backup
		metadata: {name: $backup, namespace: velero}
		spec:
		  storageLocation: r2
		  ttl: 24h
		  includedNamespaces: [$ns]
		  snapshotVolumes: false
		  defaultVolumesToFsBackup: false
	YAML
	wait_phase "backups.velero.io/$backup"
	kubectl delete namespace "$ns" --wait=true --timeout=120s
	kubectl create -f - <<-YAML
		apiVersion: velero.io/v1
		kind: Restore
		metadata: {name: $backup-restore, namespace: velero}
		spec:
		  backupName: $backup
		  includedNamespaces: [$ns]
	YAML
	wait_phase "restores.velero.io/$backup-restore"
	value="$(kubectl -n "$ns" get configmap restore-check -o jsonpath='{.data.message}')"
	[[ "$value" == "$STAMP" ]] || fail "the restored ConfigMap holds '$value', expected '$STAMP'"
	jq -n --arg backup "$backup" '{id: "namespace-restore-smoke", backup: $backup, restore: ($backup + "-restore"),
		result: "scripts/ops/restore-drill.sh backed a ConfigMap up to R2, deleted its namespace, restored it and read the same value back."}' \
		>"$RESULTS/namespace.json"
}

# check_pod NAMESPACE POD CLAIM COMMAND: run a command with the volume on /data.
check_pod() {
	local phase=""
	kubectl -n "$1" create -f - <<-YAML
		apiVersion: v1
		kind: Pod
		metadata: {name: $2}
		spec:
		  restartPolicy: Never
		  securityContext:
		    runAsUser: 65532
		    runAsGroup: 65532
		    runAsNonRoot: true
		    fsGroup: 65532
		    seccompProfile: {type: RuntimeDefault}
		  containers:
		    - name: main
		      image: docker.io/library/busybox:1.38.0
		      command: [sh, -ec, "$4"]
		      securityContext:
		        allowPrivilegeEscalation: false
		        capabilities: {drop: [ALL]}
		      volumeMounts:
		        - {name: data, mountPath: /data}
		  volumes:
		    - name: data
		      persistentVolumeClaim: {claimName: $3}
	YAML
	for _ in $(seq 90); do
		phase="$(kubectl -n "$1" get "pod/$2" -o jsonpath='{.status.phase}')"
		[[ "$phase" == Succeeded ]] && return
		[[ "$phase" == Failed ]] && break
		sleep 2
	done
	kubectl -n "$1" logs "$2" >&2 || true
	fail "pod/$2 phase is $phase"
}

drill_snapshot() {
	local ns="drill-snapshot-$STAMP" claim
	claim='"storageClassName": "ceph-block", "accessModes": ["ReadWriteOnce"], "resources": {"requests": {"storage": "1Gi"}}'
	# shellcheck disable=SC2064 # The name must be fixed now.
	trap "kubectl delete namespace $ns --ignore-not-found --wait=false" EXIT
	kubectl create namespace "$ns"
	kubectl -n "$ns" create -f - <<<"{\"apiVersion\": \"v1\", \"kind\": \"PersistentVolumeClaim\", \"metadata\": {\"name\": \"source\"}, \"spec\": {$claim}}"
	check_pod "$ns" writer source "echo $STAMP > /data/check.txt; sync"
	kubectl -n "$ns" create -f - <<-YAML
		apiVersion: snapshot.storage.k8s.io/v1
		kind: VolumeSnapshot
		metadata: {name: source}
		spec:
		  volumeSnapshotClassName: ceph-block
		  source: {persistentVolumeClaimName: source}
	YAML
	kubectl -n "$ns" wait volumesnapshot/source --for=jsonpath='{.status.readyToUse}'=true --timeout=5m
	kubectl -n "$ns" create -f - <<<"{\"apiVersion\": \"v1\", \"kind\": \"PersistentVolumeClaim\", \"metadata\": {\"name\": \"restored\"}, \"spec\": {$claim, \"dataSource\": {\"apiGroup\": \"snapshot.storage.k8s.io\", \"kind\": \"VolumeSnapshot\", \"name\": \"source\"}}}"
	check_pod "$ns" reader restored "grep -x $STAMP /data/check.txt"
	jq -n '{id: "csi-pvc-snapshot-smoke",
		result: "scripts/ops/restore-drill.sh wrote a value to a Ceph volume, took a snapshot, created a new volume from it and read the same value back."}' \
		>"$RESULTS/snapshot.json"
}

[[ $# -gt 0 ]] || { sed -n '2,6s/^# //p' "$0" >&2 && exit 2; }
for drill in "$@"; do
	[[ "$drill" == namespace || "$drill" == snapshot ]] || fail "unknown drill: $drill"
done

pids=()
for drill in "$@"; do
	{
		if [[ "$drill" == namespace ]]; then drill_namespace; else drill_snapshot; fi
	} > >(sed "s/^/[$drill] /") 2>&1 &
	pids+=("$!")
done
status=0
for pid in "${pids[@]}"; do
	wait "$pid" || status=1
done

# Only a drill that got to its end has left a result file.
for result in "$RESULTS"/*.json; do
	[[ -e "$result" ]] || break
	jq --slurpfile new "$result" --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
		(.entries[] | select(.id == $new[0].id)) += ($new[0] + {last_success_at: $now, cleanup: "Scratch namespace deleted by the script."})
	' "$LEDGER" >"$RESULTS/ledger" && cp "$RESULTS/ledger" "$LEDGER"
	echo "[PASS] $(jq -r .id "$result"): recorded in ${LEDGER#"$ROOT_DIR"/}"
done
exit "$status"
