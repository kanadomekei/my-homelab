#!/usr/bin/env bash
set -euo pipefail

SOURCE_NAMESPACE="${COMPUTEINSTANCE_RESTORE_SOURCE_NAMESPACE:-vm-workloads}"
RESTORE_NAMESPACE="${COMPUTEINSTANCE_RESTORE_NAMESPACE:-${SOURCE_NAMESPACE}-restore}"
NAME="${COMPUTEINSTANCE_RESTORE_NAME:-debian-12-lan}"
BACKUP_NAME="${COMPUTEINSTANCE_RESTORE_BACKUP_NAME:-}"
RESTORE_NAME="${COMPUTEINSTANCE_RESTORE_RESTORE_NAME:-${BACKUP_NAME}-restore}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_RESTORE_WAIT_TIMEOUT:-30m}"
KEEP_RESTORE_NAMESPACE="${COMPUTEINSTANCE_RESTORE_KEEP_NAMESPACE:-false}"

section() {
	printf '\n== %s ==\n' "$1"
}

pass() {
	printf '[PASS] %s\n' "$1"
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

cleanup_restore_snapshots() {
	local snapshot_rows

	snapshot_rows="$(
		kubectl -n "$RESTORE_NAMESPACE" get volumesnapshots.snapshot.storage.k8s.io \
			-o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.boundVolumeSnapshotContentName}{"\n"}{end}' 2>/dev/null || true
	)"
	if [[ -z "$snapshot_rows" ]]; then
		return
	fi

	while read -r snapshot content; do
		[[ -n "$snapshot" ]] || continue
		kubectl -n "$RESTORE_NAMESPACE" patch "volumesnapshots.snapshot.storage.k8s.io/${snapshot}" \
			--type=merge \
			-p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
		if [[ -n "$content" ]]; then
			kubectl patch "volumesnapshotcontents.snapshot.storage.k8s.io/${content}" \
				--type=merge \
				-p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1 || true
		fi
	done <<<"$snapshot_rows"
}

require_command kubectl

if [[ -z "$BACKUP_NAME" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_BACKUP_NAME is required"
fi
if [[ "$RESTORE_NAMESPACE" == "$SOURCE_NAMESPACE" ]]; then
	fail "restore namespace must differ from source namespace"
fi

section "Preflight"
kubectl -n velero get "backups.velero.io/${BACKUP_NAME}" >/dev/null
if kubectl get namespace "$RESTORE_NAMESPACE" >/dev/null 2>&1; then
	fail "namespace/${RESTORE_NAMESPACE} already exists"
fi
pass "Backup/${BACKUP_NAME} exists and restore namespace is available"

section "Create Velero Restore"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
  labels:
    platform.kanadome.com/computeinstance: ${NAME}
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - ${SOURCE_NAMESPACE}
  excludedResources:
    - datavolumes.cdi.kubevirt.io
    - pods
    - ciliumendpoints.cilium.io
    - endpoints
    - endpointslices.discovery.k8s.io
  namespaceMapping:
    ${SOURCE_NAMESPACE}: ${RESTORE_NAMESPACE}
  restorePVs: true
EOF

kubectl -n velero wait "restores.velero.io/${RESTORE_NAME}" \
	--for=jsonpath='{.status.phase}'=Completed \
	--timeout="$WAIT_TIMEOUT"
pass "Velero Restore/${RESTORE_NAME} completed"

section "Verify restored resources"
kubectl -n "$RESTORE_NAMESPACE" get vm,pvc,secret,svc \
	-l "platform.kanadome.com/computeinstance=${NAME}" \
	-o wide
restored_pvc_count="$(
	kubectl -n "$RESTORE_NAMESPACE" get pvc \
		-l "platform.kanadome.com/computeinstance=${NAME}" \
		-o name | wc -l
)"
if [[ "$restored_pvc_count" -lt 1 ]]; then
	fail "no restored PVC found for ComputeInstance/${NAME}"
fi
restored_pvc="$(
	kubectl -n "$RESTORE_NAMESPACE" get pvc \
		-l "platform.kanadome.com/computeinstance=${NAME}" \
		-o jsonpath='{.items[0].metadata.name}'
)"
kubectl -n "$RESTORE_NAMESPACE" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${NAME}-restore-pvc-check
  labels:
    platform.kanadome.com/computeinstance: ${NAME}
    platform.kanadome.com/restore-helper: "true"
spec:
  restartPolicy: Always
  securityContext:
    runAsUser: 65532
    runAsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: pvc-check
      image: busybox:1.36.1
      command: ["sh", "-c", "sleep 3600"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
      volumeMounts:
        - name: rootdisk
          mountPath: /mnt/rootdisk
          readOnly: true
  volumes:
    - name: rootdisk
      persistentVolumeClaim:
        claimName: ${restored_pvc}
        readOnly: true
EOF
kubectl -n "$RESTORE_NAMESPACE" wait "pod/${NAME}-restore-pvc-check" \
	--for=condition=Ready \
	--timeout=10m
kubectl -n "$RESTORE_NAMESPACE" wait "pvc/${restored_pvc}" \
	--for=jsonpath='{.status.phase}'=Bound \
	--timeout=10m
pass "restored resources for ComputeInstance/${NAME} are present and PVC/${restored_pvc} binds for a read-only check Pod"

section "Cleanup"
if [[ "$KEEP_RESTORE_NAMESPACE" == "true" ]]; then
	pass "kept namespace/${RESTORE_NAMESPACE} for inspection"
else
	cleanup_restore_snapshots
	kubectl delete namespace "$RESTORE_NAMESPACE" --wait=true
	pass "deleted namespace/${RESTORE_NAMESPACE}"
fi

section "Evidence"
printf 'backup=%s\nrestore=%s\nsourceNamespace=%s\nrestoreNamespace=%s\ncomputeinstance=%s\n' \
	"$BACKUP_NAME" "$RESTORE_NAME" "$SOURCE_NAMESPACE" "$RESTORE_NAMESPACE" "$NAME"
