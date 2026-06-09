# ComputeInstance Backup Automation

This package runs stopped-snapshot backups for `ComputeInstance` objects.

There are two scheduled paths:

- legacy cadence CronJobs select opted-in `ComputeInstance` objects from
  `spec.backup`;
- `ComputeInstanceBackupSchedule` objects create one controller-owned CronJob
  per target and cadence. Each run creates a one-shot `ComputeInstanceBackup`.

The legacy automation is intentionally a thin CronJob wrapper around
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

## ComputeInstanceBackupSchedule API Controller

`ComputeInstanceBackupSchedule` is the API-managed scheduled path. It does not
run backups directly. The controller reconciles a Kubernetes `CronJob` in
`computeinstance-automation`, and each CronJob execution creates one
`ComputeInstanceBackup` request in the schedule namespace.

Flow:

```text
ComputeInstanceBackupSchedule/vm-workloads/<name>
  -> Deployment/computeinstance-backup-schedule-controller watches the schedule
  -> validates target ComputeInstance and cadence
  -> creates CronJob/cibs-<namespace>-<name> in computeinstance-automation
  -> CronJob runs computeinstance-backup-schedule-runner.sh
  -> runner creates one ComputeInstanceBackup with the selected powerPolicy
  -> ComputeInstanceBackup controller performs the actual backup workflow
```

The schedule controller owns only the generated CronJob. Backup execution,
artifacts, and per-run status remain owned by `ComputeInstanceBackup`.

## ComputeInstanceBackup API Controller

The controller is the first implementation path for the
`ComputeInstanceBackup` API. It is intentionally small and still uses the same
script ConfigMap as the CronJobs.

Flow:

```text
ComputeInstanceBackup/vm-workloads/<name>
  -> Deployment/computeinstance-backup-controller watches the request
  -> validates ComputeInstance, root PVC, and selected power policy
  -> creates a short-lived Job in computeinstance-automation
  -> Job runs computeinstance-backup.sh with policy-specific stop/start env
  -> controller reads Job and Velero Backup status
  -> controller writes ComputeInstanceBackup.status
```

Runner Job environment:

| Variable | Value |
| --- | --- |
| `COMPUTEINSTANCE_BACKUP_NAMESPACE` | Backup request namespace |
| `COMPUTEINSTANCE_BACKUP_NAME` | `spec.targetRef.name` |
| `COMPUTEINSTANCE_BACKUP_BACKUP_NAME` | Deterministic Velero Backup name |
| `COMPUTEINSTANCE_BACKUP_MODE` | `StoppedSnapshot` or `OnlineSnapshot` |
| `COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED` | `true` for `RequireStopped`, `false` for `AutoStopStart` |
| `COMPUTEINSTANCE_BACKUP_RESTART_AFTER` | `false` for `RequireStopped`, `true` for `AutoStopStart` |

`powerPolicy: RequireStopped` refuses to run when a VMI exists.
`powerPolicy: AutoStopStart` lets the runner stop a running VM, take the
stopped CSI snapshot, and restore `spec.power=Running` when the VM was running
before the backup.
`mode: OnlineSnapshot` with `powerPolicy: SnapshotOnly` keeps the VMI running
and creates a crash-consistent Velero CSI snapshot of the labeled root PVC.

The backup controller records the minimal restore read model in
`ComputeInstanceBackup.status.sourceSpec`: image, size, SSH username, and SSH
public key Secret name. The runner also labels the root PVC and SSH public key
Secret so the Velero Backup contains both the disk snapshot input and the key
material needed by a later stopped restore.

The controller keeps Velero Backup artifacts after the request completes. The
runner Job is a temporary execution detail; the user-facing result is
`ComputeInstanceBackup.status`.

## ComputeInstanceRestore API Controller

The restore controller is the first implementation path for the
`ComputeInstanceRestore` API. It restores into a different namespace and creates
a stopped `ComputeInstance`; it never overwrites the source namespace or powers
on the restored VM.

Flow:

```text
ComputeInstanceRestore/vm-workloads/<name>
  -> Deployment/computeinstance-restore-controller watches the request
  -> validates completed ComputeInstanceBackup and Velero Backup artifact
  -> creates a short-lived Job in computeinstance-automation
  -> Job creates a Velero Restore for the backed-up root PVC, CSI snapshot metadata, and SSH public key Secret
  -> Job ensures the SSH public key Secret exists in the restore namespace
  -> Job creates a stopped ComputeInstance with storage.existingRootPVC
  -> controller verifies the restored PVC, the generated KubeVirt VM Halted state, and writes ComputeInstanceRestore.status
```

Restore MVP safety rules:

- `spec.target.namespace` must differ from the request namespace.
- `spec.target.power` is `Stopped` only.
- `spec.target.lan.enabled` is `false` only.
- new backups carry the source image, size, SSH username, and SSH public key
  Secret name in `ComputeInstanceBackup.status.sourceSpec`; old backups can
  fall back to the live source `ComputeInstance` only when it still exists.
- the restored root PVC keeps the Velero-restored PVC name, and the target
  `ComputeInstance` attaches it via `storage.existingRootPVC`.
- the restore namespace must not already contain the source root PVC name or
  target-named ComputeInstance, KubeVirt VM/VMI, or SSH Service. A restore
  request fails instead of guessing between old and newly restored resources.
- completion requires the generated KubeVirt `VirtualMachine` to exist with
  `runStrategy: Halted` and no matching `VirtualMachineInstance`.

The controller deletes only the temporary runner Job when the restore request is
deleted. It keeps the Velero Restore artifact and restored namespace for
operator inspection.

When deleting an inspection namespace, delete the restored `ComputeInstance`
first and wait for its Crossplane composed resources to disappear before
deleting the namespace. Deleting the namespace first can leave
`objects.kubernetes.m.crossplane.io` finalizers behind until an operator cleans
them up.

## Go Controller Candidate

`go-controller-candidate.yaml` defines the controller-runtime implementation as
a disabled candidate Deployment with `replicas: 0`. Keep it disabled until a
digest-pinned image has been published with
`home-server/scripts/build/computeinstance-automation-image-publish.sh`.
The default image repository is
`harbor.lan.kanadome.com/platform/computeinstance-automation`; override the
Harbor registry or project through the publish script environment variables if
needed.

The image is pulled from the private LAN Harbor registry with
`harbor-platform-publisher-pull-secret`. The Secret is materialized in
`computeinstance-automation` from
`secret/data/harbor/robot/platform-publisher`; the Go candidate will not start
without this pull secret.

The shell controllers remain the active execution path. To test the Go
candidate, create only temporary requests labeled
`platform.kanadome.com/controller-runtime-candidate=true`, then scale the
candidate Deployment in a controlled live parity run. The candidate Deployment
uses `--watch-label-selector` with that label, so unlabeled production
`ComputeInstanceBackupSchedule` and `ComputeInstanceRestore` requests remain on
the shell controller path.

Cutover order:

1. Keep the candidate label selector enabled and run labeled parity smoke tests
   for `ComputeInstanceBackupSchedule` and `ComputeInstanceRestore`.
2. Scale down the matching shell controller before removing or broadening the
   candidate selector.
3. Scale the Go controller candidate to one replica and watch generated
   CronJobs, runner Jobs, request status, and controller logs.
4. Roll back by scaling the Go controller to zero and the shell controller back
   to one replica.

Do not run the shell schedule/restore controllers and the Go candidate against
the same requests during normal operation.

Live parity smoke procedure:

1. Scale the shell `computeinstance-backup-controller`,
   `computeinstance-backup-schedule-controller`, and
   `computeinstance-restore-controller` Deployments to zero.
2. Scale `computeinstance-automation-controller-candidate` to one replica and
   verify it pulls the digest-pinned Harbor image.
3. Create a labeled, suspended `ComputeInstanceBackupSchedule` and verify the
   generated CronJob is also suspended.
4. Create a labeled `ComputeInstanceRestore` using a completed
   `ComputeInstanceBackup` source and verify the runner Job is created. Delete
   the restore request immediately unless this is an intentional full restore
   drill.
5. Delete all temporary API requests, generated Jobs/CronJobs, Velero Restore
   artifacts, and restore namespaces.
6. Scale the Go candidate back to zero and restore the shell controllers to one
   replica each.

The first schedule and restore parity smoke was verified on 2026-06-09. The
restore smoke intentionally stopped after runner Job creation; it did not
promote the Go candidate to the production path.
