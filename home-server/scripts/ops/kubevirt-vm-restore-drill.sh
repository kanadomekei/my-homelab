#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NS="${KUBEVIRT_VM_RESTORE_DRILL_NAMESPACE:-kv-vm-restore-smoke}"
RESTORE_NS="${KUBEVIRT_VM_RESTORE_DRILL_RESTORE_NAMESPACE:-${NS}-restore}"
VM_NAME="${KUBEVIRT_VM_RESTORE_DRILL_VM_NAME:-restore-smoke}"
PVC_NAME="${KUBEVIRT_VM_RESTORE_DRILL_PVC_NAME:-vm-disk}"
BACKUP_NAME="${KUBEVIRT_VM_RESTORE_DRILL_BACKUP_NAME:-manual-kubevirt-vm-pvc-$(date +%Y%m%d%H%M%S)}"
RESTORE_NAME="${KUBEVIRT_VM_RESTORE_DRILL_RESTORE_NAME:-${BACKUP_NAME}-restore}"
TTL="${KUBEVIRT_VM_RESTORE_DRILL_TTL:-24h}"
KEEP_ON_FAILURE="${KUBEVIRT_VM_RESTORE_DRILL_KEEP_ON_FAILURE:-false}"
WAIT_TIMEOUT="${KUBEVIRT_VM_RESTORE_DRILL_WAIT_TIMEOUT:-20m}"

created_resources="false"
cleanup_done="false"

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

cleanup_on_failure() {
	if [[ "$created_resources" != "true" || "$cleanup_done" == "true" ]]; then
		return
	fi

	if [[ "$KEEP_ON_FAILURE" == "true" ]]; then
		printf '[WARN] keeping restore drill resources for inspection\n' >&2
		return
	fi

	kubectl delete namespace "$RESTORE_NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
	kubectl delete namespace "$NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}

ensure_namespace_absent() {
	local namespace="$1"
	if kubectl get namespace "$namespace" >/dev/null 2>&1; then
		fail "namespace/$namespace already exists"
	fi
}

trap cleanup_on_failure EXIT

cd "$ROOT_DIR"

require_command kubectl

if [[ "$NS" == "vm-workloads" || "$RESTORE_NS" == "vm-workloads" ]]; then
	fail "refusing to run disposable restore drill in vm-workloads"
fi
if [[ "$NS" == "$RESTORE_NS" ]]; then
	fail "source and restore namespaces must differ"
fi

section "Preflight"
kubectl -n velero get backupstoragelocation r2 >/dev/null
kubectl get volumesnapshotclass ceph-block >/dev/null
kubectl get crd virtualmachines.kubevirt.io >/dev/null
ensure_namespace_absent "$NS"
ensure_namespace_absent "$RESTORE_NS"
pass "Velero, CSI snapshots, KubeVirt, and disposable namespaces are ready"

section "Create stopped disposable VM data"
kubectl create namespace "$NS"
created_resources="true"

kubectl -n "$NS" apply -f - <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: ${PVC_NAME}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: kubevirt-vm-restore-drill
spec:
  storageClassName: ceph-block
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
---
apiVersion: v1
kind: Pod
metadata:
  name: writer
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: kubevirt-vm-restore-drill
spec:
  restartPolicy: Never
  securityContext:
    runAsUser: 65532
    runAsGroup: 65532
    fsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: writer
      image: busybox:1.36.1
      command: ["sh", "-c", "mkdir -p /data/kubevirt-drill && echo kubevirt-vm-pvc-ok > /data/kubevirt-drill/check.txt"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        capabilities:
          drop: ["ALL"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: ${PVC_NAME}
EOF

kubectl -n "$NS" wait pod/writer \
	--for=jsonpath='{.status.phase}'=Succeeded \
	--timeout=3m

kubectl -n "$NS" apply -f - <<EOF
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: ${VM_NAME}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: kubevirt-vm-restore-drill
spec:
  runStrategy: Halted
  template:
    metadata:
      labels:
        kubevirt.io/domain: ${VM_NAME}
    spec:
      domain:
        devices:
          disks:
            - name: rootdisk
              disk:
                bus: virtio
        resources:
          requests:
            memory: 128Mi
      volumes:
        - name: rootdisk
          persistentVolumeClaim:
            claimName: ${PVC_NAME}
EOF
pass "stopped VM object and populated PVC created"

section "Create Velero CSI snapshot backup"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP_NAME}
  namespace: velero
spec:
  storageLocation: r2
  ttl: ${TTL}
  includedNamespaces:
    - ${NS}
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait "backups.velero.io/${BACKUP_NAME}" \
	--for=jsonpath='{.status.phase}'=Completed \
	--timeout="$WAIT_TIMEOUT"
kubectl -n velero describe "backups.velero.io/${BACKUP_NAME}" | grep -E 'Phase:|Csi Volume Snapshots' || true
pass "Velero backup completed: $BACKUP_NAME"

section "Restore into disposable namespace"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - ${NS}
  namespaceMapping:
    ${NS}: ${RESTORE_NS}
  restorePVs: true
EOF

kubectl -n velero wait "restores.velero.io/${RESTORE_NAME}" \
	--for=jsonpath='{.status.phase}'=Completed \
	--timeout="$WAIT_TIMEOUT"
pass "Velero restore completed: $RESTORE_NAME"

section "Verify restored PVC data"
kubectl -n "$RESTORE_NS" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: reader
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: kubevirt-vm-restore-drill
spec:
  restartPolicy: Never
  securityContext:
    runAsUser: 65532
    runAsGroup: 65532
    fsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: reader
      image: busybox:1.36.1
      command: ["sh", "-c", "cat /data/kubevirt-drill/check.txt | grep kubevirt-vm-pvc-ok"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        capabilities:
          drop: ["ALL"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: ${PVC_NAME}
EOF

kubectl -n "$RESTORE_NS" wait pod/reader \
	--for=jsonpath='{.status.phase}'=Succeeded \
	--timeout=3m
kubectl -n "$RESTORE_NS" get "vm/${VM_NAME}" "pvc/${PVC_NAME}" pod/reader
pass "restored stopped VM object and PVC data verified"

section "Cleanup disposable namespaces"
kubectl delete namespace "$RESTORE_NS" --wait=true
kubectl delete namespace "$NS" --wait=true
cleanup_done="true"

section "Evidence"
printf 'backup=%s\nrestore=%s\nsourceNamespace=%s\nrestoreNamespace=%s\nresult=stopped VM object and ceph-block PVC restored; reader Pod verified kubevirt-vm-pvc-ok\n' \
	"$BACKUP_NAME" "$RESTORE_NAME" "$NS" "$RESTORE_NS"
