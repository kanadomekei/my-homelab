# Velero Restore Drill

Run this monthly or after changing Velero, R2 credentials, Vault, or storage.
The drill must prove both backup and restore, not only backup creation.

```bash
cd /home/kanadome/my-cozystack
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
```

## Preconditions

```bash
kubectl -n velero get pods
kubectl -n velero get backupstoragelocation r2
kubectl -n velero get schedules
kubectl -n kube-system get deploy snapshot-controller
kubectl get volumesnapshotclass
```

Expected:

- Velero server is `1/1 Running`;
- `node-agent` is `3/3`;
- `BackupStorageLocation/r2` is `Available`;
- `snapshot-controller` is available;
- `VolumeSnapshotClass/ceph-block` exists;
- all schedules are `Enabled`.

## Namespace Restore Smoke Test

This is safe to run any time.

```bash
NS=velero-smoke-test
BACKUP_NAME="manual-smoke-$(date +%Y%m%d%H%M%S)"
RESTORE_NAME="${BACKUP_NAME}-restore"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create configmap restore-check \
  --from-literal=message="velero-r2-ok" \
  --dry-run=client -o yaml | kubectl apply -f -

cat <<EOF | kubectl apply -f -
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP_NAME}
  namespace: velero
spec:
  storageLocation: r2
  ttl: 24h
  includedNamespaces:
    - ${NS}
  snapshotVolumes: false
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait backup/${BACKUP_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=300s

kubectl delete namespace "$NS" --wait=true

cat <<EOF | kubectl apply -f -
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - ${NS}
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=300s

kubectl -n "$NS" get configmap restore-check -o jsonpath='{.data.message}{"\n"}'
kubectl delete namespace "$NS" --wait=true
```

Expected output: `velero-r2-ok`.

Warnings about `kube-root-ca.crt` already existing are acceptable for this
smoke test.

## Kite PVC Restore Drill

Use a maintenance window. Restore into a temporary namespace first.

```bash
BACKUP_NAME="<completed-app-data-backup>"
RESTORE_NAME="kite-restore-drill-$(date +%Y%m%d%H%M%S)"

cat <<EOF | kubectl apply -f -
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - kite-system
  namespaceMapping:
    kite-system: kite-restore-drill
  restorePVs: true
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n kite-restore-drill get pvc,pods,svc
```

Clean up:

```bash
kubectl delete namespace kite-restore-drill --wait=true
```

## CSI PVC Snapshot Smoke Test

This validates Ceph RBD snapshots without touching production workloads.

```bash
NS=snapshot-smoke

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

cat <<EOF | kubectl -n "$NS" apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: source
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
      command: ["sh", "-c", "echo snapshot-ok > /data/check.txt"]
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
        claimName: source
EOF

kubectl -n "$NS" wait pod/writer \
  --for=jsonpath='{.status.phase}'=Succeeded \
  --timeout=3m

cat <<EOF | kubectl -n "$NS" apply -f -
apiVersion: snapshot.storage.k8s.io/v1
kind: VolumeSnapshot
metadata:
  name: source-snapshot
spec:
  volumeSnapshotClassName: ceph-block
  source:
    persistentVolumeClaimName: source
EOF

kubectl -n "$NS" wait volumesnapshot/source-snapshot \
  --for=jsonpath='{.status.readyToUse}'=true \
  --timeout=5m

cat <<EOF | kubectl -n "$NS" apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: restored
spec:
  storageClassName: ceph-block
  dataSource:
    name: source-snapshot
    kind: VolumeSnapshot
    apiGroup: snapshot.storage.k8s.io
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 1Gi
---
apiVersion: v1
kind: Pod
metadata:
  name: reader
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
      command: ["sh", "-c", "cat /data/check.txt | grep snapshot-ok"]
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
        claimName: restored
EOF

kubectl -n "$NS" wait pod/reader \
  --for=jsonpath='{.status.phase}'=Succeeded \
  --timeout=3m

kubectl delete namespace "$NS" --wait=true
```

Expected: `reader` succeeds after reading `snapshot-ok` from the restored PVC.

## KubeVirt VM PVC Snapshot Drill

Run this only during a VM maintenance window. Stop the VM before taking the
backup, restore into a separate namespace, and start the restored VM only after
inspecting the PVCs.

```bash
VM_NS="<vm-namespace>"
VM_NAME="<vm-name>"
BACKUP_NAME="manual-vm-snapshot-$(date +%Y%m%d%H%M%S)"
RESTORE_NAME="${BACKUP_NAME}-restore"

virtctl -n "$VM_NS" stop "$VM_NAME"
kubectl -n "$VM_NS" wait "vmi/${VM_NAME}" --for=delete --timeout=5m

cat <<EOF | kubectl apply -f -
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP_NAME}
  namespace: velero
spec:
  storageLocation: r2
  ttl: 168h
  includedNamespaces:
    - ${VM_NS}
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait backup/${BACKUP_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

cat <<EOF | kubectl apply -f -
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE_NAME}
  namespace: velero
spec:
  backupName: ${BACKUP_NAME}
  includedNamespaces:
    - ${VM_NS}
  namespaceMapping:
    ${VM_NS}: ${VM_NS}-restore-drill
  restorePVs: true
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n "${VM_NS}-restore-drill" get vm,vmi,pvc,pods
```

Clean up the restore namespace after inspection:

```bash
kubectl delete namespace "${VM_NS}-restore-drill" --wait=true
```

## Evidence To Record

Record the following in an ops note or issue:

- backup name;
- restore name;
- backup phase;
- restore phase;
- R2 `BackupStorageLocation` phase;
- `VolumeSnapshotClass/ceph-block` status;
- any warnings and whether they are acceptable.
