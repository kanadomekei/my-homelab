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

require_command kubectl

if [[ -z "$BACKUP_NAME" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_BACKUP_NAME is required"
fi
if [[ "$RESTORE_NAMESPACE" == "$SOURCE_NAMESPACE" ]]; then
	fail "restore namespace must differ from source namespace"
fi

section "Preflight"
kubectl -n velero get "backup/${BACKUP_NAME}" >/dev/null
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
  namespaceMapping:
    ${SOURCE_NAMESPACE}: ${RESTORE_NAMESPACE}
  restorePVs: true
EOF

kubectl -n velero wait "restore/${RESTORE_NAME}" \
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
pass "restored resources for ComputeInstance/${NAME} are present"

section "Cleanup"
if [[ "$KEEP_RESTORE_NAMESPACE" == "true" ]]; then
	pass "kept namespace/${RESTORE_NAMESPACE} for inspection"
else
	kubectl delete namespace "$RESTORE_NAMESPACE" --wait=true
	pass "deleted namespace/${RESTORE_NAMESPACE}"
fi

section "Evidence"
printf 'backup=%s\nrestore=%s\nsourceNamespace=%s\nrestoreNamespace=%s\ncomputeinstance=%s\n' \
	"$BACKUP_NAME" "$RESTORE_NAME" "$SOURCE_NAMESPACE" "$RESTORE_NAMESPACE" "$NAME"
