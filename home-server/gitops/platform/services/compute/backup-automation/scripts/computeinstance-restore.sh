#!/usr/bin/env bash
set -euo pipefail

SOURCE_NAMESPACE="${COMPUTEINSTANCE_RESTORE_SOURCE_NAMESPACE:-vm-workloads}"
SOURCE_NAME="${COMPUTEINSTANCE_RESTORE_SOURCE_NAME:-}"
SOURCE_ROOT_PVC="${COMPUTEINSTANCE_RESTORE_SOURCE_ROOT_PVC:-}"
SOURCE_IMAGE="${COMPUTEINSTANCE_RESTORE_SOURCE_IMAGE:-debian-12}"
SOURCE_SIZE="${COMPUTEINSTANCE_RESTORE_SOURCE_SIZE:-small}"
SOURCE_SSH_USERNAME="${COMPUTEINSTANCE_RESTORE_SOURCE_SSH_USERNAME:-}"
SOURCE_SSH_SECRET="${COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET:-}"
BACKUP_NAME="${COMPUTEINSTANCE_RESTORE_BACKUP_NAME:-}"
RESTORE_NAMESPACE="${COMPUTEINSTANCE_RESTORE_NAMESPACE:-${SOURCE_NAMESPACE}-restore}"
RESTORE_NAME="${COMPUTEINSTANCE_RESTORE_RESTORE_NAME:-${BACKUP_NAME}-restore}"
TARGET_NAME="${COMPUTEINSTANCE_RESTORE_NAME:-${SOURCE_NAME}-restore}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_RESTORE_WAIT_TIMEOUT:-30m}"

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

if [[ -z "$SOURCE_NAME" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_SOURCE_NAME is required"
fi
if [[ -z "$SOURCE_ROOT_PVC" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_SOURCE_ROOT_PVC is required"
fi
if [[ -z "$BACKUP_NAME" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_BACKUP_NAME is required"
fi
if [[ "$RESTORE_NAMESPACE" == "$SOURCE_NAMESPACE" ]]; then
	fail "restore namespace must differ from source namespace"
fi

section "Preflight"
kubectl -n velero get "backups.velero.io/${BACKUP_NAME}" >/dev/null
if kubectl -n "$RESTORE_NAMESPACE" get "computeinstance/${TARGET_NAME}" >/dev/null 2>&1; then
	fail "ComputeInstance/${TARGET_NAME} already exists in namespace/${RESTORE_NAMESPACE}"
fi
if kubectl -n "$RESTORE_NAMESPACE" get "virtualmachine.kubevirt.io/${TARGET_NAME}" >/dev/null 2>&1; then
	fail "VirtualMachine/${TARGET_NAME} already exists in namespace/${RESTORE_NAMESPACE}"
fi
if kubectl -n "$RESTORE_NAMESPACE" get "virtualmachineinstance.kubevirt.io/${TARGET_NAME}" >/dev/null 2>&1; then
	fail "VirtualMachineInstance/${TARGET_NAME} already exists in namespace/${RESTORE_NAMESPACE}"
fi
if kubectl -n "$RESTORE_NAMESPACE" get "service/${TARGET_NAME}-ssh" >/dev/null 2>&1; then
	fail "Service/${TARGET_NAME}-ssh already exists in namespace/${RESTORE_NAMESPACE}"
fi
if kubectl -n "$RESTORE_NAMESPACE" get "pvc/${SOURCE_ROOT_PVC}" >/dev/null 2>&1; then
	fail "PVC/${SOURCE_ROOT_PVC} already exists in namespace/${RESTORE_NAMESPACE}; use an empty restore namespace or remove the old drill"
fi
if [[ -z "$SOURCE_SSH_USERNAME" || -z "$SOURCE_SSH_SECRET" ]]; then
	fail "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_USERNAME and COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET are required"
fi
pass "Backup/${BACKUP_NAME} exists and source spec for ComputeInstance/${SOURCE_NAME} is available"

section "Create restore namespace"
if ! kubectl get namespace "$RESTORE_NAMESPACE" >/dev/null 2>&1; then
	kubectl create namespace "$RESTORE_NAMESPACE"
fi
pass "namespace/${RESTORE_NAMESPACE} exists"

section "Create Velero Restore"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
  labels:
    platform.kanadome.com/computeinstance: ${SOURCE_NAME}
    platform.kanadome.com/computeinstance-restore-target: ${TARGET_NAME}
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - ${SOURCE_NAMESPACE}
  includedResources:
    - persistentvolumeclaims
    - secrets
    - volumesnapshots.snapshot.storage.k8s.io
    - volumesnapshotcontents.snapshot.storage.k8s.io
  namespaceMapping:
    ${SOURCE_NAMESPACE}: ${RESTORE_NAMESPACE}
  restorePVs: true
EOF

kubectl -n velero wait "restores.velero.io/${RESTORE_NAME}" \
	--for=jsonpath='{.status.phase}'=Completed \
	--timeout="$WAIT_TIMEOUT"
pass "Velero Restore/${RESTORE_NAME} completed"

section "Find restored root PVC"
restored_pvc="$SOURCE_ROOT_PVC"
if ! kubectl -n "$RESTORE_NAMESPACE" get "pvc/${restored_pvc}" >/dev/null 2>&1; then
	fail "PVC/${restored_pvc} was not restored into namespace/${RESTORE_NAMESPACE}"
fi
kubectl -n "$RESTORE_NAMESPACE" wait "pvc/${restored_pvc}" \
	--for=jsonpath='{.status.phase}'=Bound \
	--timeout=5s >/dev/null 2>&1 || true
if [[ "$(kubectl -n "$RESTORE_NAMESPACE" get "pvc/${restored_pvc}" -o jsonpath='{.status.phase}' 2>/dev/null || true)" != "Bound" ]]; then
	section "Bind restored root PVC"
	kubectl -n "$RESTORE_NAMESPACE" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${TARGET_NAME}-restore-pvc-bind
  labels:
    app.kubernetes.io/name: ${TARGET_NAME}
    app.kubernetes.io/part-of: computeinstance-restore
    platform.kanadome.com/computeinstance: ${TARGET_NAME}
    platform.kanadome.com/restore-helper: "true"
spec:
  restartPolicy: Always
  securityContext:
    runAsUser: 65532
    runAsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: pvc-bind
      image: busybox:1.36.1
      command: ["sh", "-c", "sleep 3600"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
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
	kubectl -n "$RESTORE_NAMESPACE" wait "pod/${TARGET_NAME}-restore-pvc-bind" \
		--for=condition=Ready \
		--timeout=10m
fi
kubectl -n "$RESTORE_NAMESPACE" wait "pvc/${restored_pvc}" \
	--for=jsonpath='{.status.phase}'=Bound \
	--timeout=10m
kubectl -n "$RESTORE_NAMESPACE" delete "pod/${TARGET_NAME}-restore-pvc-bind" --ignore-not-found --wait=false
pass "PVC/${restored_pvc} is Bound"

section "Ensure SSH public key Secret"
ssh_secret="$SOURCE_SSH_SECRET"
username="$SOURCE_SSH_USERNAME"
image="$SOURCE_IMAGE"
size="$SOURCE_SIZE"
if [[ -z "$ssh_secret" ]]; then
	fail "source backup status does not define SSH public key Secret name"
fi
if [[ -z "$username" ]]; then
	fail "source backup status does not define SSH username"
fi
if [[ -z "$image" ]]; then
	image="debian-12"
fi
if [[ -z "$size" ]]; then
	size="small"
fi
target_secret_data="$(
	kubectl -n "$RESTORE_NAMESPACE" get "secret/${ssh_secret}" \
		-o go-template='{{range $key,$value := .data}}{{printf "%s %s\n" $key $value}}{{end}}' 2>/dev/null || true
)"
if [[ -n "$target_secret_data" ]]; then
	pass "Secret/${ssh_secret} restored into namespace/${RESTORE_NAMESPACE}"
else
	secret_type="$(kubectl -n "$SOURCE_NAMESPACE" get "secret/${ssh_secret}" -o jsonpath='{.type}' 2>/dev/null || true)"
	secret_data="$(
		kubectl -n "$SOURCE_NAMESPACE" get "secret/${ssh_secret}" \
			-o go-template='{{range $key,$value := .data}}{{printf "%s %s\n" $key $value}}{{end}}' 2>/dev/null || true
	)"
	if [[ -z "$secret_data" ]]; then
		fail "SSH public key Secret/${ssh_secret} was not restored and source Secret has no data"
	fi
	{
		cat <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${ssh_secret}
  namespace: ${RESTORE_NAMESPACE}
  labels:
    app.kubernetes.io/name: ${TARGET_NAME}
    app.kubernetes.io/part-of: computeinstance-restore
    platform.kanadome.com/computeinstance: ${TARGET_NAME}
type: ${secret_type:-Opaque}
data:
EOF
		while read -r key value; do
			[[ -n "$key" && -n "$value" ]] || continue
			printf '  %s: %s\n' "$key" "$value"
		done <<<"$secret_data"
	} | kubectl apply -f -
	pass "Secret/${ssh_secret} copied to namespace/${RESTORE_NAMESPACE}"
fi

section "Create stopped ComputeInstance"
kubectl apply -f - <<EOF
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstance
metadata:
  name: ${TARGET_NAME}
  namespace: ${RESTORE_NAMESPACE}
  labels:
    app.kubernetes.io/name: ${TARGET_NAME}
    app.kubernetes.io/part-of: computeinstance-restore
    platform.kanadome.com/computeinstance: ${TARGET_NAME}
    platform.kanadome.com/restored-from-computeinstance: ${SOURCE_NAME}
spec:
  image: ${image}
  size: ${size}
  storage:
    existingRootPVC: ${restored_pvc}
  access:
    ssh:
      username: ${username}
      publicKeySecretRef:
        name: ${ssh_secret}
    lan:
      enabled: false
      ipMode: Auto
  power: Stopped
  backup:
    enabled: false
    schedule: manual
    retention: 168h
EOF
kubectl -n "$RESTORE_NAMESPACE" get "computeinstance/${TARGET_NAME}" >/dev/null
pass "ComputeInstance/${TARGET_NAME} created stopped with existingRootPVC=${restored_pvc}"

section "Evidence"
printf 'backup=%s\nrestore=%s\nsourceNamespace=%s\nsourceComputeInstance=%s\nrestoreNamespace=%s\ntargetComputeInstance=%s\nrootPVC=%s\n' \
	"$BACKUP_NAME" "$RESTORE_NAME" "$SOURCE_NAMESPACE" "$SOURCE_NAME" "$RESTORE_NAMESPACE" "$TARGET_NAME" "$restored_pvc"
