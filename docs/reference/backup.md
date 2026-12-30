# Backup

This page records the backup design. Use `../runbooks/velero-restore-drill.md`
for restore commands, drills, and evidence updates.

## Platform

Velero is the cluster backup tool. Cloudflare R2 is the off-cluster
S3-compatible object store.

| Item | Value |
| --- | --- |
| Namespace | `velero` |
| Helm chart | `vmware-tanzu/velero` |
| Velero | `v1.18.1` |
| AWS plugin | `velero/velero-plugin-for-aws:v1.14.0` |
| BackupStorageLocation | `r2` |
| R2 bucket | `home-lab-backup` |
| R2 prefix | `velero/plain-talos` |
| R2 endpoint | `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com` |
| Credentials source | Vault path `secret/data/velero/cloudflare-r2` |
| Materialized Secret | `velero/velero-cloud-credentials` |

Velero is installed through Flux and depends on External Secrets Operator
materializing the R2 credentials from Vault.

## etcd

The cluster has one control plane, so its etcd holds the only live copy of the
cluster state. `etcd-backup.timer` on the RTX 4070 PC saves a snapshot every day
at 04:45, or after the next boot if the PC was off. Files go to
`~/backups/etcd` as `etcd-<time>.db.zst`; the newest 14 are kept.

The snapshots contain Kubernetes Secrets. Keep them out of Git, and do not
upload them unencrypted. They survive a loss of the control plane, but not of
the PC.

| Task | Command |
| --- | --- |
| Back up now | `systemctl --user start etcd-backup` |
| Check the last run | `systemctl --user status etcd-backup` |
| Unpack a snapshot | `zstd -d <file> -o etcd.db` |

Restore only when etcd is lost: it replaces the whole cluster state. On a
control plane that was installed again with the same machine config and has an
empty etcd, run this in place of the normal bootstrap:

```bash
talosctl -n 192.168.11.10 bootstrap --recover-from=./etcd.db
```

On 2026-12-30 a snapshot was loaded into a throwaway local etcd and all keys were
readable. The Talos recovery itself has not been drilled. Ceph and Vault data are not
in etcd and need their own recovery.

## Vault

`vault-backup.timer` on the RTX 4070 PC saves a Raft snapshot every day at 04:50
to `~/backups/vault` and keeps 14. The content is encrypted by Vault and needs
the unseal keys. Restore: `../runbooks/vault-manual-unseal.md`.

## Not Backed Up

| Data | Why |
| --- | --- |
| Harbor images | Can be built and pushed again |
| Grafana, Prometheus, Alertmanager | Dashboards and rules are in Git; metrics are kept 7 days |
| Kubernetes Secrets in Velero | ESO recreates them from Vault, and the bucket must not hold them |

## Snapshot Support

- The CSI snapshot controller is installed.
- `VolumeSnapshotClass/ceph-block` is the default snapshot class.
- Velero CSI support is enabled with `EnableCSI`.
- Scheduled app-data backups still use filesystem backup.

Filesystem backup is intentional for scheduled app data. Vault, databases, and
running VM disks should not be treated as crash-consistent only because the CSI
snapshot API exists.

## Schedules

Six schedules are declared. Retention is intentionally simple: daily backups
for seven days, weekly backups for four weeks, and monthly backups for about
three months.

| Schedule | Cron | TTL | Scope |
| --- | --- | --- | --- |
| `cluster-resources-daily` | `0 18 * * *` | `168h` | Resource backup only |
| `app-data-daily` | `30 18 * * *` | `168h` | Filesystem backup for selected app namespaces |
| `cluster-resources-weekly` | `0 19 * * 0` | `672h` | Resource backup only |
| `app-data-weekly` | `30 19 * * 0` | `672h` | Filesystem backup for selected app namespaces |
| `cluster-resources-monthly` | `0 20 1 * *` | `2160h` | Resource backup only |
| `app-data-monthly` | `30 20 1 * *` | `2160h` | Filesystem backup for selected app namespaces |

App-data schedules include:

- `kite-system`
- `vault`

## Retention

Velero TTL is the primary retention mechanism. R2 lifecycle is a secondary
safety net:

- abort incomplete multipart uploads after 7 days;
- expire objects under `velero/plain-talos/backups/` after 120 days.

Never add an age-based expiration rule that covers `velero/plain-talos/kopia/`.
Kopia keeps long-lived blobs such as `kopia.repository` (repository format and
wrapped encryption key) and pack blobs that later snapshots still reference.
Object age says nothing about whether a blob is still in use, so an R2 expiry
on that prefix corrupts the repository once its oldest blobs age out. Kopia
garbage collection runs through the Velero repository maintenance jobs.

This happened once: the original rule covered all of `velero/plain-talos/`, the
repositories created on 2026-06-07 lost `kopia.repository` on 2026-10-05, and
every app-data backup after that failed with `repository not initialized in the
provided storage`. Snapshots in the broken repositories were unrecoverable. The
repositories were deleted and re-initialized on 2026-12-16.

The intended rule set is tracked in
`../../dev/bootstrap/cloudflare/r2-home-lab-backup-lifecycle.json`.
`update` replaces every rule on the bucket, so review the current rules and
the dry-run request before applying:

```bash
export CLOUDFLARE_ACCOUNT_ID=cbe99eea7a3062601170e6b35dcb630d
nix develop -c cf r2 buckets lifecycle get home-lab-backup
nix develop -c cf r2 buckets lifecycle update home-lab-backup \
  --rules @dev/bootstrap/cloudflare/r2-home-lab-backup-lifecycle.json --dry-run
nix develop -c cf r2 buckets lifecycle update home-lab-backup \
  --rules @dev/bootstrap/cloudflare/r2-home-lab-backup-lifecycle.json
```

`dev/scripts/ops/status-check.sh weekly` verifies the live rules, including
that no expiration rule reaches `velero/plain-talos/kopia/`.

## Restore Policy

Restore capability must be proven regularly, not assumed from successful backup
creation. The evidence ledger is
`../runbooks/restore-drill-evidence.json`.

Drill cadence:

| Drill | Cadence |
| --- | --- |
| Namespace restore smoke test | Monthly |
| CSI PVC snapshot smoke test | Monthly |
| Vault Raft snapshot and restore tabletop | Monthly snapshot, quarterly tabletop |
| Kite PVC restore drill | Quarterly or before large Kite changes |
| KubeVirt VM PVC snapshot drill | Quarterly for `ComputeInstance/vm-workloads/debian-12-lan` |
| Destructive rebuild tabletop | Twice a year |

Run and record drills with `../runbooks/velero-restore-drill.md`.

## VM Disks

KubeVirt VM disks are not considered safely restorable from crash-consistent
snapshots while the guest is running. Stop the generated
`VirtualMachine/vm-workloads/debian-12-lan` before taking manual CSI snapshot
backups of its PVC namespace.

For `ComputeInstance`-managed VMs, prefer stopping the `ComputeInstance` through
`spec.power: Stopped` before the backup so Crossplane and the generated
KubeVirt VM agree on the desired state. Restore drills should restore into a
separate namespace and keep the restored VM stopped until the PVCs have been
inspected.

Velero CSI backup needs a Pod reference to discover a PVC volume. The
ComputeInstance backup helper creates a temporary read-only helper Pod for the
stopped root PVC, then verifies that the Velero Backup reports completed CSI
snapshots.

Use `dev/scripts/ops/kubevirt-vm-restore-drill.sh` for the recurring
disposable stopped-VM restore drill before touching production VM disks.

For VM-specific guidance, see `virtualization.md` and
`../runbooks/velero-restore-drill.md`.

## ComputeInstance Backup Automation

VM backups have a legacy cadence CronJob path and an API-managed schedule path.
Both ultimately reuse the same stopped-snapshot helper because it owns the
risky part of the workflow: stop the VM through `ComputeInstance.spec.power`,
create the temporary read-only snapshot source Pod, create the Velero CSI
Backup, verify that a CSI snapshot completed, remove the helper Pod, and
restore the original power state.

API direction is tracked in `../design/compute/computeinstance-next-phase.md`. The
current split is:

- `ComputeInstance` keeps backup policy metadata only;
- `ComputeInstanceBackup` represents one stopped-snapshot backup request and
  its resulting Velero artifact status. `mode: OnlineSnapshot` is also
  available for crash-consistent CSI snapshots while the VMI stays running.
  `powerPolicy` decides whether the VM must already be stopped, may be stopped
  and restarted by the runner, or must remain online with `SnapshotOnly`. Its
  status stores the source image, size, SSH username, and SSH public key Secret
  name needed by restore;
- `ComputeInstanceBackupSchedule` represents one recurring backup policy for a
  target ComputeInstance. The controller creates one Kubernetes CronJob, and
  each CronJob execution creates a one-shot `ComputeInstanceBackup`;
- `ComputeInstanceRestore` represents one safe restore request into a separate
  namespace and a stopped restored VM.
  The restore namespace must not already contain the source root PVC name or
  target-named ComputeInstance, KubeVirt VM/VMI, or SSH Service. Completion
  requires the generated KubeVirt `VirtualMachine` to exist with
  `runStrategy: Halted` and no matching `VirtualMachineInstance`.

The API implementation path uses small controllers. Backup Jobs reuse
`computeinstance-backup.sh`; schedule resources create CronJobs that emit
one-shot `ComputeInstanceBackup` requests; restore Jobs create a Velero Restore
for the backed-up root PVC, CSI snapshot metadata, and SSH public key Secret,
then create a stopped `ComputeInstance` with `storage.existingRootPVC`. The
legacy cadence CronJobs can remain until the API schedule path has enough
operational history to replace them. Temporal is the preferred future workflow
engine once backup, restore, app deployment, and other platform operations need
durable cross-resource workflow history.

The GitOps package is:

```text
../../k8s/control-plane/services/compute/backup-automation
```

The backup policy fields are interpreted as follows:

| Field | Automation Meaning |
| --- | --- |
| `backup.enabled=false` | Never selected by automation. |
| `backup.enabled=true` with `schedule=manual` | Eligible for manual helper runs only; not selected by scheduled automation. |
| `schedule=daily` | Selected by the daily CronJob. |
| `schedule=weekly` | Selected by the weekly CronJob. |
| `schedule=monthly` | Selected by the monthly CronJob. |
| `retention` | Passed through to Velero Backup `spec.ttl`. |

The automation runs one CronJob per cadence. Each CronJob lists
`ComputeInstance` objects, filters to `backup.enabled=true` and its own
`backup.schedule`, and then calls the helper once per matching VM.

Initial scope is namespace allow-list based, not cluster-wide. It starts with
`vm-workloads` only; add namespaces explicitly after their owners
accept VM stop windows and restore expectations. Do not use all-namespaces
selection until RBAC, concurrency, and maintenance windows are designed for
multiple tenants.

Scheduled backups are stopped-VM backups. The CronJob is allowed to interrupt
guest workload availability during the configured backup window. SSH
`Service/type: LoadBalancer` stays present, but the guest is unreachable while
the VMI is stopped. Failed runs must restore the original `spec.power` when
the helper stopped the VM. If the VM was already stopped before the backup, it
must remain stopped.

Recommended windows:

| Cadence | Cron | Use |
| --- | --- | --- |
| daily | `10 18 * * *` | Short retention VM backups after cluster resource backups start. |
| weekly | `10 19 * * 0` | Longer retention VM backups after weekly resource backups start. |
| monthly | `10 20 1 * *` | Longest retention VM backups after monthly resource backups start. |

Each CronJob uses `concurrencyPolicy: Forbid` and the runner processes selected
VMs sequentially. That avoids overlapping runs of the same cadence and reduces
Ceph snapshot load. Increase concurrency only after measuring duration and
storage impact.

Restore automation should be separate from backup automation. At least monthly,
run a ComputeInstance restore drill from the most recent completed automated
backup into a disposable namespace. The drill must prove that the Velero
Restore reaches `Completed` and the restored root PVC becomes `Bound` for a
read-only check Pod. It must not expose the restored VM on LAN or restore
directly over the production namespace.

Latest ComputeInstance-specific drill:

| Item | Value |
| --- | --- |
| Backup API request | `restore-online-smoke-20260609192045-backup` |
| Velero Backup | `computeinstancebackup-vm-workloads-restore-online-smoke-2026060` |
| Restore API request | `restore-online-smoke-20260609192045` |
| Velero Restore | `computeinstancerestore-vm-workloads-restore-online-smoke-202606` |
| Velero CSI snapshots | `1/1` completed |
| Backup mode | `OnlineSnapshot`; source `debian-12-lan` stayed `Running` and `Ready=True` |
| Restore result | `Completed`; restored KubeVirt VM object was `Stopped` |
| Restored PVC check | `debian-12-lan-root` was `Bound` in `vm-workloads-restore-restore-online-smoke-20260609192045` |
| Cleanup | Temporary API requests, runner Jobs, and restore namespace were deleted after evidence capture. Delete restored `ComputeInstance` resources before deleting restore namespaces to avoid Crossplane Object finalizer cleanup. |

Latest ComputeInstance backup API smoke checks:

| Item | Value |
| --- | --- |
| Auto stop/start request | `autostop-smoke-20260609193538` |
| Auto stop/start result | `Completed`; `StoppedSnapshot` with `powerPolicy: AutoStopStart` produced `1` CSI snapshot and returned `debian-12-lan` to `Running` / `Ready=True`. |
| Auto stop/start Velero Backup | `computeinstancebackup-vm-workloads-autostop-smoke-2026060919353` |
| Schedule request | `schedule-smoke-20260609193812` |
| Schedule result | `Ready`; created suspended CronJob `cibs-vm-workloads-schedule-smoke-20260609193812` with `10 19 * * 0` in `Asia/Tokyo`. |
| Cleanup | Temporary backup and schedule API requests, generated CronJob, and runner Job were deleted after evidence capture. |

## Rebuild Recovery Order

For a destructive rebuild, restore in this order:

1. Rebuild Talos and bootstrap Flux from Git.
2. Confirm Cilium, Rook/Ceph, Vault, External Secrets, and Velero are healthy.
3. Manually unseal Vault.
4. Recreate or verify the R2 credentials at `secret/data/velero/cloudflare-r2`.
5. Confirm `BackupStorageLocation/r2` is `Available`.
6. Restore application namespaces from Velero.
7. Reconcile Flux and compare restored state with Git desired state.

Use `../runbooks/plain-k8s-destructive-rebuild.md` for the full destructive
rebuild procedure.
