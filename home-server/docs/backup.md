# Backup

Velero is the cluster backup tool. Cloudflare R2 is used as the S3-compatible
off-cluster object store.

## Current Design

- Namespace: `velero`
- Helm chart: `vmware-tanzu/velero`
- Velero: `v1.18.1`
- AWS plugin: `velero/velero-plugin-for-aws:v1.14.0`
- R2 bucket: `home-lab-backup`
- R2 prefix: `velero/plain-talos`
- R2 endpoint: `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com`
- Credentials source: Vault path `secret/data/velero/cloudflare-r2`
- Kubernetes Secret materialized by ESO: `velero/velero-cloud-credentials`
- R2 lifecycle safety rule: expire `velero/plain-talos/` objects after 120 days
- CSI snapshot controller: installed
- Default VolumeSnapshotClass: `ceph-block`
- Velero CSI support: enabled with `EnableCSI`

The HelmRelease is enabled after the R2 S3 API credentials are stored in Vault.

## Store R2 Credentials

Create a Cloudflare R2 API token with Object Read & Write permission scoped to
the `home-lab-backup` bucket. Store the resulting Access Key ID and Secret
Access Key in Vault:

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export VAULT_TOKEN="$(jq -r '.root_token' /home/kanadome/my-cozystack/.local/vault-init.json)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault kv put \
  secret/velero/cloudflare-r2 \
  access_key_id="<R2_ACCESS_KEY_ID>" \
  secret_access_key="<R2_SECRET_ACCESS_KEY>"
```

## Reconcile Velero

After ESO creates `velero/velero-cloud-credentials`, reconcile the HelmRelease:

```bash
flux -n velero reconcile helmrelease velero --with-source
```

Check status:

```bash
kubectl -n velero get pods
kubectl -n velero get backupstoragelocation
kubectl -n velero get schedules
kubectl -n kube-system get deploy snapshot-controller
kubectl get volumesnapshotclass
```

## Backup Schedules

Six schedules are declared. The retention policy is intentionally simple:
daily backups are kept for seven days, weekly backups for four weeks, and
monthly backups for about three months.

| Schedule | Cron | TTL | Scope |
| --- | --- | --- | --- |
| `cluster-resources-daily` | `0 18 * * *` | `168h` | Resource backup only |
| `app-data-daily` | `30 18 * * *` | `168h` | Filesystem backup for selected app namespaces |
| `cluster-resources-weekly` | `0 19 * * 0` | `672h` | Resource backup only |
| `app-data-weekly` | `30 19 * * 0` | `672h` | Filesystem backup for selected app namespaces |
| `cluster-resources-monthly` | `0 20 1 * *` | `2160h` | Resource backup only |
| `app-data-monthly` | `30 20 1 * *` | `2160h` | Filesystem backup for selected app namespaces |

The app-data schedules include:

- `kite-system`
- `vault`
- `kubevirt-manager`
- `wasmcloud`

KubeVirt VM disks are not treated as crash-consistent while the guest is
running. Stop important VMs before taking a manual CSI snapshot backup of their
PVC namespace.

The scheduled app-data backups still use Velero filesystem backup. This is
intentional: Vault, databases, and running VM disks should not be treated as
crash-consistent just because the CSI snapshot API exists.

## R2 Lifecycle

Velero TTL is the primary retention mechanism. R2 lifecycle is configured as a
secondary safety net:

```bash
nix develop -c wrangler r2 bucket lifecycle list home-lab-backup
```

Expected lifecycle rules:

- abort incomplete multipart uploads after 7 days;
- expire objects under `velero/plain-talos/` after 120 days.

## Manual Restore Smoke Test

Use this to prove that R2 backups can be restored. It creates a temporary
namespace, backs up a ConfigMap, deletes the namespace, restores it, verifies
the value, and removes the temporary namespace again.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig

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

## Kite PVC Restore Drill

Run this only during a maintenance window. It restores into a temporary
namespace first so the production `kite-system` namespace is not overwritten.
Exclude Flux and External Secrets resources; restoring those into the drill
namespace can still target production Helm releases.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig

BACKUP_NAME="<completed-kite-backup>"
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

After inspection, delete the drill namespace:

```bash
kubectl delete namespace kite-restore-drill --wait=true
```

## Cluster Rebuild Recovery Order

For a destructive rebuild, restore in this order:

1. Rebuild Talos and bootstrap Flux from Git.
2. Confirm Cilium, Rook/Ceph, Vault, External Secrets, and Velero are healthy.
3. Manually unseal Vault.
4. Recreate or verify the R2 credentials at `secret/data/velero/cloudflare-r2`.
5. Confirm `BackupStorageLocation/r2` is `Available`.
6. Restore application namespaces from Velero.
7. Reconcile Flux and compare restored state with Git desired state.

Use `../runbooks/plain-k8s-destructive-rebuild.md` for the full tabletop and
destructive rebuild order. The current tabletop evidence includes successful
namespace, Kite PVC, KubeVirt VM PVC, and Vault Raft snapshot drills.
