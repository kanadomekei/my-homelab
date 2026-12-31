# Backup

What is backed up, where to, and for how long.

## Platform

Velero is the cluster backup tool. Cloudflare R2 is the off-cluster
S3-compatible object store.

| Item | Value |
| --- | --- |
| Namespace | `velero` |
| BackupStorageLocation | `r2` |
| R2 bucket | `home-lab-backup` |
| R2 prefix | `velero/plain-talos` |
| R2 endpoint | `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com` |
| Credentials source | Vault path `secret/data/velero/cloudflare-r2` |
| Materialized Secret | `velero/velero-cloud-credentials` |

Velero is installed through Flux and depends on External Secrets Operator
materializing the R2 credentials from Vault.

## etcd

Each of the three control planes holds a copy of the cluster state, but a mistaken
delete reaches all of them. `etcd-backup.timer` on the RTX 4070 PC saves a snapshot every day
at 04:45 from the first node that answers, or after the next boot if the PC was off. Files go to
`~/backups/etcd` as `etcd-<time>.db.zst`; the newest 14 are kept.

The snapshots contain Kubernetes Secrets. Keep them out of Git, and do not
upload them unencrypted. An encrypted copy goes to R2; see
[Copies Off The PC](#copies-off-the-pc).

| Task | Command |
| --- | --- |
| Back up now | `systemctl --user start etcd-backup` |
| Check the last run | `systemctl --user status etcd-backup` |
| Unpack a snapshot | `zstd -d <file> -o etcd.db` |

Restore only when two or more members are lost for good: it replaces the whole
cluster state. With one member lost, repair that node instead. On a control plane that
was installed again with the same machine config and has an empty etcd, run this in
place of the normal bootstrap:

```bash
talosctl -n 192.168.11.10 bootstrap --recover-from=./etcd.db
```

On 2026-12-30 a snapshot was loaded into a throwaway local etcd and all keys were
readable. The Talos recovery was rehearsed in three VMs the same day: recover on
one node, then wipe `EPHEMERAL` on the others one at a time and let them rejoin. Never
start the old members together first. It has not been drilled with a snapshot of this
cluster. Ceph and Vault data are not in etcd and need their own recovery.

## Vault

`vault-backup.timer` on the RTX 4070 PC saves a Raft snapshot every day at 04:50
to `~/backups/vault` and keeps 14. The content is encrypted by Vault and needs
the unseal keys. The timer logs in as the ServiceAccount `vault/vault-backup`, whose
Vault role may only read a snapshot. Restore: `../runbooks/vault-manual-unseal.md`.

## Copies Off The PC

`offsite-backup.timer` on the RTX 4070 PC runs every day at 05:10. It encrypts the
newest etcd, Vault and Open WebUI backups with the same password as Kopia, uploads
them under `pc-backups/` in the bucket, and reads each one back to compare it. R2
deletes the copies after 90 days.

| Task | Command |
| --- | --- |
| Copy now | `systemctl --user start offsite-backup` |
| Show the copies | `hosts/rtx4070/offsite-backup.sh list` |
| Get one back | `hosts/rtx4070/offsite-backup.sh get <key> <new file>` |

Without the script, any S3 client can download a copy, and `gpg --decrypt` opens it with
the password.

## Not Backed Up

| Data | Why |
| --- | --- |
| Harbor images | Can be built and pushed again |
| Grafana, Prometheus, Alertmanager | Dashboards and rules are in Git; metrics are kept 7 days |
| Kubernetes Secrets in Velero | ESO recreates them from Vault, and the bucket must not hold them |

## Schedules

| Schedule | Time (UTC) | Kept | Content |
| --- | --- | --- | --- |
| `cluster-resources-*` | 18:00 daily, 19:00 Sunday, 20:00 on the 1st | 7, 28, 90 days | All objects except Secrets |
| `app-data-*` | 18:30 daily, 19:30 Sunday, 20:30 on the 1st | 7, 28, 90 days | Files of `kite-system` and `vault` |
| `vm-weekly` | 10:10 Sunday | 28 days | Disks of `vm-workloads` |

Alerts fire when a daily, weekly or monthly backup is overdue.

## VM Disks

`vm-weekly` takes a Ceph snapshot while the VM runs, then copies the disk to R2. The
copy is like a disk after a power cut: the file system recovers, but a database
inside the VM may lose its last writes. Stop such a database first.

A restore writes to every Ceph disk, and etcd shares those disks. `writeSparseFiles: true`
in the `Restore` skips the empty blocks. On 2026-12-30 the same disk was restored both
ways: the worst Ceph commit latency was 14 ms with the setting and 3.5 s without. The
admission policy `velero-vm-restore-sparse` refuses a restore that may include VM disks
and lacks it.

There is no general speed limit. A CPU limit on the copying Pods was considered, but
writing empty blocks needs almost no CPU, so it would slow the harmless restores most.
Backups only read from Ceph and did not raise the latency. Still avoid a restore during
other heavy work.

## Retention

Velero TTL is the primary retention mechanism. R2 lifecycle is a secondary
safety net:

- abort incomplete multipart uploads after 7 days;
- expire objects under `velero/plain-talos/backups/` after 120 days;
- expire objects under `pc-backups/` after 90 days.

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
`../../cloudflare/r2-home-lab-backup-lifecycle.json`.
`update` replaces every rule on the bucket, so review the current rules and
the dry-run request before applying:

```bash
export CLOUDFLARE_ACCOUNT_ID=cbe99eea7a3062601170e6b35dcb630d
nix develop -c cf r2 buckets lifecycle get home-lab-backup
nix develop -c cf r2 buckets lifecycle update home-lab-backup \
  --rules @cloudflare/r2-home-lab-backup-lifecycle.json --dry-run
nix develop -c cf r2 buckets lifecycle update home-lab-backup \
  --rules @cloudflare/r2-home-lab-backup-lifecycle.json
```

`scripts/ops/status-check.sh weekly` verifies the live rules, including
that no expiration rule reaches `velero/plain-talos/kopia/`.

## Encryption

Kopia encrypts file and disk backups with the password in Vault at `velero/kopia`.
Without that password, those backups cannot be read. It must also exist outside the
cluster, because Vault itself may be what has to be restored.

## Restore

A backup counts only after a restore worked. The commands and the drill dates are in
[velero-restore-drill.md](../runbooks/velero-restore-drill.md), the evidence in
[restore-drill-evidence.json](../runbooks/restore-drill-evidence.json). To rebuild
everything, use
[plain-k8s-destructive-rebuild.md](../runbooks/plain-k8s-destructive-rebuild.md).
