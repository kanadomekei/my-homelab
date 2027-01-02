# Velero Restore Drill

Run this monthly or after changing Velero, R2 credentials, Vault, or storage.
The drill must prove both backup and restore, not only backup creation.

```bash
cd /home/kanadome/prod/homelab/my-homelab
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
- `node-agent` is ready on every running node;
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
| VM disk restore drill | Quarterly | The VM keeps running |
| Destructive rebuild tabletop | Twice a year | Walk through GitOps + Velero recovery order |

After any other drill, update `restore-drill-evidence.json` by hand. Then validate it:

```bash
scripts/ci/restore-drill-status.py
```

This checks drill cadence, live Velero Backup/Restore phases when applicable,
and local Vault Raft snapshot artifacts without printing secret contents.
CI runs the same script in `--offline` mode, which validates cadence and ledger
structure but skips local `.local/` artifact existence checks.

## Namespace And Snapshot Drills

```bash
nix develop -c scripts/ops/restore-drill.sh namespace snapshot
```

- `namespace` backs a ConfigMap up to R2, deletes its namespace and restores it.
- `snapshot` takes a Ceph volume snapshot and reads it back from a new volume.

Both use scratch namespaces, so they are safe to run any time. They take less than
a minute, and a drill that passes is written to `restore-drill-evidence.json`.
Commit that change.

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
- `https://kite.kanadome.com` returns `302` (the Access login).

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

## VM Disk Restore Drill

```bash
nix develop -c scripts/ops/vm-restore-drill.sh            # newest weekly backup
nix develop -c scripts/ops/vm-restore-drill.sh <backup>   # a specific one
```

The script copies the disk from R2 into a scratch namespace, checks the partition
table and the root file system, and deletes the namespace. The running VM is not
touched. It takes about ten minutes.

## Restoring The VM For Real

The disk restore itself is drilled. This whole sequence is not.

1. Set `runStrategy: Halted` for the VM in Git, merge, and wait until the VM is gone.
2. Suspend its unit: `flux suspend kustomization vm-workloads`.
3. Keep the broken disk: note its volume with
   `kubectl -n vm-workloads get pvc debian-12-lan-root`, and set
   `persistentVolumeReclaimPolicy: Retain` on that PersistentVolume.
4. Delete `pvc/debian-12-lan-root`.
5. Create a Velero `Restore` as the script does, without `namespaceMapping`. Keep
   `writeSparseFiles: true`; the cluster refuses the restore otherwise.
   The disk is filled only when a Pod asks for it, so resume the unit and set
   `runStrategy: Always` again.
6. Delete the old PersistentVolume once the VM works.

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
scripts/ci/restore-drill-status.py
```
