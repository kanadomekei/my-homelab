# Velero + Cloudflare R2

Velero is installed by Flux in the `velero` namespace and stores backups in
Cloudflare R2.

## R2 Backup Location

- Bucket: `home-lab-backup`
- Endpoint: `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com`
- Daily prefix: `home-cloud`
- Migration test prefix: `home-cloud-migration-test`
- Region: `auto`
- S3 path style: enabled

The R2 access key is stored as a SOPS-encrypted Secret:

```text
home-server/secrets/velero/velero-r2-credentials.enc.yaml
```

## Status

```bash
kubectl get helmrelease -n velero velero
kubectl get pods -n velero
kubectl get backupstoragelocation -n velero
kubectl get schedules -n velero
kubectl get backups -n velero
kubectl get backuprepositories -n velero
```

## Current Caveat

As of 2026-06-05, the default daily cluster backup is not a migration-ready
restore point.

Observed state:

- `velero-daily-cluster-backup-20260602180053`: `Completed`
- `velero-daily-cluster-backup-20260603180054`: `PartiallyFailed`
- `velero-daily-cluster-backup-20260604180055`: `PartiallyFailed`
- latest daily backup had many `PodVolumeBackup` failures with:

```text
repository not initialized in the provided storage
```

The failures affect important namespaces such as `tenant-root`, `observability`,
and `argocd`. Some namespaces, including `garage`, `kite`, `traefik`, and
`velero-restore-test`, had successful Kopia maintenance and successful
`PodVolumeBackup` entries.

Do not use the daily `default` backup alone as the safety gate for a
LINSTOR-to-Rook/Ceph migration. Create and restore a clean migration backup
first.

## Schedules

Current schedules:

- `velero-daily-cluster-backup`
  - broad cluster backup to the `default` BSL / `home-cloud` prefix;
  - useful for metadata history, but not a migration gate because recent runs
    are `PartiallyFailed`.
- `velero-daily-critical-backup`
  - focused backup to the `migration-test` BSL / `home-cloud-migration-test`
    prefix;
  - covers `garage`, `kite`, and `traefik`;
  - intended to keep a clean, restore-testable path while the broader backup
    policy is being fixed.

## Manual Backup

```bash
velero backup create manual-$(date +%Y%m%d-%H%M%S) \
  --storage-location default \
  --default-volumes-to-fs-backup
```

## Migration Test Backup

Use the `migration-test` BackupStorageLocation for storage migration
validation. It writes to a separate R2 prefix so repository state can be tested
without deleting or mutating the existing daily backup prefix.

```bash
velero backup create migration-test-$(date +%Y%m%d-%H%M%S) \
  --storage-location migration-test \
  --default-volumes-to-fs-backup \
  --snapshot-volumes=false \
  --include-namespaces garage,kite,traefik,velero-restore-test
```

After the first focused backup succeeds, broaden the namespace list only when
each namespace has a clear restore plan. For the Cozystack migration, the
minimum migration gate is:

1. a `Completed` backup in `migration-test`;
2. a restore into a disposable namespace;
3. a restored PVC mounted by a healthy Pod;
4. the restored app/data verified at the application layer.

Known good focused backup:

```text
migration-test-20260605-193743
```

Result:

- Backup phase: `Completed`
- BSL: `migration-test`
- PodVolumeBackup: all completed for `garage`, `kite`, `traefik`, and
  `velero-restore-test`

The previous test backup `migration-test-20260605-191954` hit a transient
`BackupStorageLocation "migration-test" not found` finalizer error while the
BSL was being introduced and should not be used as a migration gate.

Known good PVC backup/restore smoke test:

```text
Backup:  migration-smoke-data-20260605-195455
Restore: migration-smoke-restore-20260605-200137
Source:  velero-smoke-source/smoke-data
Target:  velero-smoke-restore/smoke-data
Marker:  velero-smoke-20260605
```

Result:

- Backup phase: `Completed`
- PodVolumeBackup: `Completed`
- Restore phase: `Completed`
- Restored marker file was readable from the restored PVC
- Restore warnings: 2 non-blocking warnings
  - `kube-root-ca.crt` already existed in the target namespace;
  - `VolumeGroupSnapshotContent` cleanup was skipped because the CRD is not
    installed.

One restore-specific caveat was observed: restored Pods may retain
Kube-OVN/Multus network annotations from the source Pod. In this smoke test,
the restored Pod initially failed CNI setup with `AddressConflict`. Removing
the restored Pod's stale `k8s.v1.cni.cncf.io/*` and `ovn.kubernetes.io/*`
annotations allowed kubelet to retry networking, after which the Pod became
`Running` and Velero completed the PodVolumeRestore.

For a real migration, prefer a restore resource modifier that strips CNI
runtime annotations from restored Pods, or restore PVC data first and recreate
workload Pods from GitOps manifests.

## Restore-Test Notes

The current `velero-restore-test/restore-web` Pod is `Running` but not `Ready`
because nginx returns `403` for `/`. The PVC is mounted, but the mounted
directory has no `index.html`, so the readiness probe is not a reliable restore
signal.

For future restore tests, use an explicit test workload that writes a known
file to the PVC before backup and verifies that exact file after restore. The
`migration-smoke-data-20260605-195455` test is the current reference example.

Useful checks:

```bash
kubectl get pod,pvc -n velero-restore-test
kubectl logs -n velero-restore-test deploy/restore-web --tail=50
kubectl describe pod -n velero-restore-test -l app=restore-web
```

## Notes

- Cloudflare R2 public access is not required.
- Cloudflare R2 CORS is not required for Velero.
- The R2 token should be scoped to the `home-lab-backup` bucket with object
  read/write/delete permissions.
- `snapshotsEnabled` is disabled because R2 is used as S3-compatible object
  storage, not as a CSI volume snapshot provider.
