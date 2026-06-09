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

## Cadence

| Drill | Cadence | Notes |
| --- | --- | --- |
| Namespace restore smoke test | Monthly | Safe to run any time |
| CSI PVC snapshot smoke test | Monthly | Validates Ceph RBD snapshot and restore |
| Kite PVC restore drill | Quarterly or before large Kite changes | Restore into `kite-restore-drill` only |
| Vault Raft snapshot backup and restore tabletop | Monthly snapshot, quarterly tabletop | Do not overwrite production Vault |
| KubeVirt VM PVC snapshot drill | Quarterly for `ComputeInstance/vm-workloads/debian-12-lan` | Stop the generated VM first |
| Destructive rebuild tabletop | Twice a year | Walk through GitOps + Velero recovery order |

After each drill, update `restore-drill-evidence.json` and validate it:

```bash
home-server/scripts/ci/restore-drill-status.py
```

This checks drill cadence, live Velero Backup/Restore phases when applicable,
and local Vault Raft snapshot artifacts without printing secret contents.
CI runs the same script in `--offline` mode, which validates cadence and ledger
structure but skips local `.local/` artifact existence checks.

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

Kite is GitOps-managed. Do not restore Flux or ESO controller resources into
the drill namespace. A plain namespace-mapped restore can recreate
`HelmRelease` objects that still target `kite-system`, and deleting the drill
namespace can then remove production Helm-managed resources. Exclude Flux and
External Secrets resources during the drill.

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
  excludedResources:
    - helmreleases.helm.toolkit.fluxcd.io
    - helmcharts.source.toolkit.fluxcd.io
    - helmrepositories.source.toolkit.fluxcd.io
    - gitrepositories.source.toolkit.fluxcd.io
    - kustomizations.kustomize.toolkit.fluxcd.io
    - externalsecrets.external-secrets.io
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n kite-restore-drill get pvc,pods,svc
kubectl -n velero get podvolumerestore -l velero.io/restore-name=${RESTORE_NAME}
```

Clean up:

```bash
kubectl delete namespace kite-restore-drill --wait=true
```

After cleanup, verify production Kite was not affected:

```bash
kubectl -n kite-system get pvc,pods,svc
flux -n kite-system get helmrelease kite
curl -k -sS -o /dev/null -w 'https://kite.kanadome.com %{http_code}\n' https://kite.kanadome.com
```

Expected:

- restored `kite-restore-drill/kite-storage` is `Bound`;
- the matching `PodVolumeRestore` is `Completed`;
- production `kite-system/kite-storage` remains `Bound`;
- production Kite Pod remains `1/1 Running`;
- `https://kite.kanadome.com` returns `200`.

## Kite Production PVC Recovery

Use this only if production Kite PVC data must be restored. This is disruptive.

```bash
BACKUP_NAME="<completed-kite-backup>"
RESTORE_NAME="kite-prod-data-restore-$(date +%Y%m%d%H%M%S)"

flux -n kite-system suspend helmrelease kite

kubectl -n kite-system delete deploy/kite svc/kite pvc/kite-storage \
  --ignore-not-found \
  --wait=true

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
  restorePVs: true
  excludedResources:
    - helmreleases.helm.toolkit.fluxcd.io
    - helmcharts.source.toolkit.fluxcd.io
    - helmrepositories.source.toolkit.fluxcd.io
    - gitrepositories.source.toolkit.fluxcd.io
    - kustomizations.kustomize.toolkit.fluxcd.io
    - externalsecrets.external-secrets.io
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n velero get podvolumerestore -l velero.io/restore-name=${RESTORE_NAME}
kubectl -n kite-system wait deploy/kite --for=condition=Available --timeout=5m

flux -n kite-system resume helmrelease kite
flux -n kite-system reconcile helmrelease kite --with-source

kubectl -n kite-system get pvc,pods,svc
curl -k -sS -o /dev/null -w 'https://kite.kanadome.com %{http_code}\n' https://kite.kanadome.com
```

## Vault Raft Snapshot And Restore Tabletop

Do not restore over the production `vault` namespace during a routine drill.
This tabletop makes sure the required inputs and order are known before an
incident.

```bash
kubectl -n vault get pods,pvc
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault operator raft list-peers
unset VAULT_TOKEN
kubectl -n velero get backup --sort-by=.metadata.creationTimestamp | tail -20
kubectl -n velero describe backup <completed-app-data-backup>
kubectl -n vault get externalsecret 2>/dev/null || true
kubectl get clustersecretstore vault
```

Confirm and record:

- the selected backup includes the `vault` namespace and PVC data;
- a recent Raft snapshot exists in encrypted off-machine storage;
- all unseal shares are available outside the cluster;
- the root token is available only for break-glass recovery;
- Vault writers would be stopped before any real restore;
- restored Vault Pods would be unsealed before ESO-dependent apps are expected
  to recover;
- restoring Vault to an older point in time also rolls back every Vault-backed
  secret.

For a real restore, use a maintenance window and prefer restoring into an
isolated cluster or lab namespace first. Restoring Vault PVCs in place is a
destructive point-in-time rollback.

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

The last non-production drill used a stopped test VM and a `ceph-block` PVC.
Velero completed one CSI volume snapshot, restored the VM object into a mapped
namespace, and a reader Pod verified `kubevirt-vm-pvc-ok` from the restored PVC.

Evidence from the last drill:

- backup: `manual-kubevirt-vm-pvc-20260607131129`;
- restore: `manual-kubevirt-vm-pvc-20260607131129-restore`;
- CSI snapshots attempted/completed: `1/1`;
- restored VM: `restore-smoke`, `Stopped`;
- restored PVC: `vm-disk`, `Bound`;
- reader Pod: `Completed`;
- cleanup: source and restore namespaces deleted.

### Existing VM Drill

For a `ComputeInstance`-managed VM, stop the `ComputeInstance` rather than only
running `virtctl stop` against the generated VM. This keeps Crossplane desired
state and KubeVirt state aligned while the snapshot is taken.

If the maintenance window may exceed the Flux reconciliation interval, either
make the temporary `spec.power: Stopped` change through Git or suspend the
`vm-workloads` Kustomization for the window and resume it after the production
VM is running again.

```bash
VM_NS="vm-workloads"
CI_NAME="debian-12-lan"
VM_NAME="${CI_NAME}"
BACKUP_NAME="manual-vm-snapshot-$(date +%Y%m%d%H%M%S)"
RESTORE_NAME="${BACKUP_NAME}-restore"
RESTORE_NS="${VM_NS}-restore-drill"

kubectl -n "$VM_NS" patch computeinstance "$CI_NAME" \
  --type=merge \
  -p '{"spec":{"power":"Stopped"}}'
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

kubectl -n "$VM_NS" patch computeinstance "$CI_NAME" \
  --type=merge \
  -p '{"spec":{"power":"Running"}}'
kubectl -n "$VM_NS" wait "vmi/${VM_NAME}" \
  --for=condition=Ready \
  --timeout=10m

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
    ${VM_NS}: ${RESTORE_NS}
  restorePVs: true
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n "${RESTORE_NS}" get computeinstance,vm,vmi,pvc,pods
```

The restored namespace is for inspection only. Do not expose the restored VM on
the production LAN unless you first remove or change generated LoadBalancer
Services and confirm that no duplicate IP can be advertised.

Clean up the restore namespace after inspection:

```bash
kubectl delete namespace "${RESTORE_NS}" --wait=true
```

### Disposable Test VM Drill

Use this when validating VM restore mechanics without touching production
workloads. The VM is never started; the drill proves that a VM object and its
PVC can be snapshotted and restored.

Run the automated drill:

```bash
nix develop -c home-server/scripts/ops/kubevirt-vm-restore-drill.sh
```

The script creates a temporary namespace, writes a marker into a `ceph-block`
PVC, creates a stopped KubeVirt VM object, takes a Velero CSI snapshot backup,
restores into a separate namespace, verifies the restored PVC with a reader
Pod, prints the backup and restore names, and deletes the temporary namespaces.

The equivalent manual flow is:

```bash
NS=kv-vm-restore-smoke
RESTORE_NS=${NS}-restore
BACKUP_NAME="manual-kubevirt-vm-pvc-$(date +%Y%m%d%H%M%S)"
RESTORE_NAME="${BACKUP_NAME}-restore"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

cat <<EOF | kubectl -n "$NS" apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: vm-disk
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
        claimName: vm-disk
EOF

kubectl -n "$NS" wait pod/writer \
  --for=jsonpath='{.status.phase}'=Succeeded \
  --timeout=3m

cat <<EOF | kubectl -n "$NS" apply -f -
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: restore-smoke
spec:
  runStrategy: Halted
  template:
    metadata:
      labels:
        kubevirt.io/domain: restore-smoke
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
            claimName: vm-disk
EOF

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
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait backup/${BACKUP_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

kubectl -n velero describe backup/${BACKUP_NAME} | grep -E 'Csi Volume Snapshots|Phase:'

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
  namespaceMapping:
    ${NS}: ${RESTORE_NS}
  restorePVs: true
EOF

kubectl -n velero wait restore/${RESTORE_NAME} \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=20m

cat <<EOF | kubectl -n "$RESTORE_NS" apply -f -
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
        claimName: vm-disk
EOF

kubectl -n "$RESTORE_NS" wait pod/reader \
  --for=jsonpath='{.status.phase}'=Succeeded \
  --timeout=3m

kubectl -n "$RESTORE_NS" get vm,pvc,pod
kubectl delete namespace "$RESTORE_NS" --wait=true
kubectl delete namespace "$NS" --wait=true
```

## Evidence To Record

Record the following in `restore-drill-evidence.json` and, when useful, in an
ops note or issue:

- backup name;
- restore name;
- backup phase;
- restore phase;
- R2 `BackupStorageLocation` phase;
- `VolumeSnapshotClass/ceph-block` status;
- any warnings and whether they are acceptable.

Use this template:

```text
Date:
Operator:
Drill:
Backup:
Restore:
Namespaces:
PVCs:
Result:
Warnings:
Cleanup completed:
Follow-up:
```

Run the ledger check after updating the evidence:

```bash
home-server/scripts/ci/restore-drill-status.py
```
