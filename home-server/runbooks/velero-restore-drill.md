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
```

Expected:

- Velero server is `1/1 Running`;
- `node-agent` is `3/3`;
- `BackupStorageLocation/r2` is `Available`;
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

## Evidence To Record

Record the following in an ops note or issue:

- backup name;
- restore name;
- backup phase;
- restore phase;
- R2 `BackupStorageLocation` phase;
- any warnings and whether they are acceptable.
