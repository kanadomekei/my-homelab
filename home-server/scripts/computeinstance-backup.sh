#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${COMPUTEINSTANCE_BACKUP_NAMESPACE:-vm-workloads}"
NAME="${COMPUTEINSTANCE_BACKUP_NAME:-debian-12-lan}"
BACKUP_NAME="${COMPUTEINSTANCE_BACKUP_BACKUP_NAME:-manual-computeinstance-${NAME}-$(date +%Y%m%d%H%M%S)}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_BACKUP_WAIT_TIMEOUT:-30m}"
ALLOW_DISABLED="${COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED:-false}"
RESTART_AFTER="${COMPUTEINSTANCE_BACKUP_RESTART_AFTER:-true}"
stopped_by_script="false"
restored_power="false"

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

jsonpath() {
	kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" -o "jsonpath=$1" 2>/dev/null || true
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

restore_power_on_failure() {
	if [[ "$stopped_by_script" != "true" || "$restored_power" == "true" || "$RESTART_AFTER" != "true" ]]; then
		return
	fi
	printf '[WARN] restoring ComputeInstance/%s power after failure\n' "$NAME" >&2
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Running"}}' >/dev/null 2>&1 || true
}

trap restore_power_on_failure EXIT

require_command kubectl

section "Preflight"
kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" >/dev/null
kubectl -n velero get backupstoragelocation r2 >/dev/null
kubectl get volumesnapshotclass ceph-block >/dev/null

backup_enabled="$(jsonpath '{.status.backupEnabled}')"
backup_retention="$(jsonpath '{.status.backupRetention}')"
root_pvc="$(jsonpath '{.status.rootPVC}')"
power="$(jsonpath '{.spec.power}')"
phase="$(jsonpath '{.status.phase}')"

if [[ -z "$root_pvc" ]]; then
	fail "ComputeInstance/${NAME} does not report status.rootPVC"
fi
if [[ "$backup_enabled" != "true" && "$ALLOW_DISABLED" != "true" ]]; then
	fail "ComputeInstance/${NAME} backup is disabled; set COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED=true to override"
fi
if [[ -z "$backup_retention" ]]; then
	backup_retention="168h"
fi
if [[ -z "$power" ]]; then
	power="Running"
fi
pass "ComputeInstance/${NAME} phase=${phase:-missing} rootPVC=${root_pvc} ttl=${backup_retention}"

section "Label root PVC"
kubectl -n "$NAMESPACE" label "pvc/${root_pvc}" \
	"platform.kanadome.com/computeinstance=${NAME}" \
	"platform.kanadome.com/backup-enabled=true" \
	--overwrite
pass "PVC/${root_pvc} has ComputeInstance backup labels"

section "Stop ComputeInstance"
if kubectl -n "$NAMESPACE" get "vmi/${NAME}" >/dev/null 2>&1; then
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Stopped"}}'
	kubectl -n "$NAMESPACE" wait "vmi/${NAME}" --for=delete --timeout=10m
	stopped_by_script="true"
	pass "VirtualMachineInstance/${NAME} stopped"
else
	pass "VirtualMachineInstance/${NAME} is already absent"
fi

section "Create Velero Backup"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP_NAME}
  namespace: velero
  labels:
    platform.kanadome.com/computeinstance: ${NAME}
spec:
  storageLocation: r2
  ttl: ${backup_retention}
  includedNamespaces:
    - ${NAMESPACE}
  labelSelector:
    matchLabels:
      platform.kanadome.com/computeinstance: ${NAME}
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait "backup/${BACKUP_NAME}" \
	--for=jsonpath='{.status.phase}'=Completed \
	--timeout="$WAIT_TIMEOUT"
kubectl -n velero get "backup/${BACKUP_NAME}" \
	-o custom-columns='NAME:.metadata.name,PHASE:.status.phase,CSI_ATTEMPTED:.status.csiVolumeSnapshotsAttempted,CSI_COMPLETED:.status.csiVolumeSnapshotsCompleted'
pass "Velero Backup/${BACKUP_NAME} completed"

section "Restore power state"
if [[ "$power" == "Running" && "$RESTART_AFTER" == "true" ]]; then
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Running"}}'
	kubectl -n "$NAMESPACE" wait "vmi/${NAME}" --for=condition=Ready --timeout=10m
	restored_power="true"
	pass "ComputeInstance/${NAME} restarted"
else
	pass "ComputeInstance/${NAME} left stopped"
fi

section "Evidence"
printf 'backup=%s\nnamespace=%s\ncomputeinstance=%s\nrootPVC=%s\nretention=%s\n' \
	"$BACKUP_NAME" "$NAMESPACE" "$NAME" "$root_pvc" "$backup_retention"
