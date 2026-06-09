# ComputeInstance Backup Automation

This package runs scheduled stopped-VM backups for opted-in `ComputeInstance`
objects.

The automation is intentionally a thin CronJob wrapper around
`home-server/scripts/ops/computeinstance-backup.sh`. It does not create or own
ComputeInstances. It only selects existing ComputeInstances where:

- `status.backupEnabled=true`
- `status.backupSchedule` matches the CronJob cadence
- the namespace is in the allow-list

Initial allow-list:

- `vm-workloads`

CronJobs:

| Name | Schedule | Time Zone |
| --- | --- | --- |
| `computeinstance-backup-daily` | `10 18 * * *` | `Asia/Tokyo` |
| `computeinstance-backup-weekly` | `10 19 * * 0` | `Asia/Tokyo` |
| `computeinstance-backup-monthly` | `10 20 1 * *` | `Asia/Tokyo` |

Each CronJob uses `concurrencyPolicy: Forbid` so a slow backup does not overlap
with the next run of the same cadence.

The CronJob mounts script copies from `scripts/` because Flux/Kustomize does not
allow `ConfigMapGenerator` file references outside this package path. Keep those
copies in sync with the operator helpers in `home-server/scripts/ops/`.
