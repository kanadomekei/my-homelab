# ComputeInstance Next Phase

This note defines the next design phase for the `ComputeInstance` API. It is a
working design, not a final architecture decision.

The goal is to grow the home-cloud VM platform toward a small self-service IaaS
surface without turning the current `ComputeInstance` resource into a large
workflow controller.

## Current API

`ComputeInstance` is the current Crossplane-backed VM request API.

| Item | Current value |
| --- | --- |
| API | `platform.kanadome.com/v1alpha1` |
| Kind | `ComputeInstance` |
| Composition | `standard-computeinstance` |
| GitOps path | `home-server/gitops/platform/services/compute/computeinstance` |
| Workload path | `home-server/gitops/workloads/vms/production` |

The current API supports:

- standard KubeVirt VM creation from catalog images;
- `image`: `debian-12`, `ubuntu-24.04`, `fedora-44`, `nixos-26.05`;
- `size`: `small`, `medium`, `large`;
- generated root disks from CDI `DataSource` objects;
- existing root PVC handoff through `spec.storage.existingRootPVC`;
- explicit generated disk lifecycle through `spec.storage.deletionPolicy`;
- power control through `spec.power`;
- SSH public key injection from a same-namespace Secret;
- LAN SSH exposure through Cilium L2 LoadBalancer IPAM;
- backup selection metadata through `spec.backup`;
- UI-oriented status fields such as `phase`, `rootPVC`, `diskDeletionPolicy`,
  `rootDiskSource`, `rootDiskManaged`, `rootDiskRetainedOnDelete`, `vmReady`,
  `sshReady`, `lanIP`, `sshCommand`, and `restartRequired`.

The current Composition creates these lower-level resources:

- cloud-init `Secret`;
- CDI `DataVolume` for generated root disks;
- KubeVirt `VirtualMachine`;
- SSH `Service/type: LoadBalancer`.

Generated resources are owned by Crossplane and should not be committed back to
Git.

## Design Principles

Keep `ComputeInstance` focused on desired VM state:

- image;
- size;
- root disk source and lifecycle;
- access mode;
- power state;
- backup policy metadata.

Do not turn `ComputeInstance` into a history, workflow, or backup execution
resource. Operations that have a start time, result, retries, artifacts, or
audit history should become separate resources.

Prefer small APIs that map cleanly to UI forms. A portal should be able to
render most fields as select boxes, toggles, and references.

Keep production changes GitOps-friendly. Direct Kubernetes API creation can be
allowed for lab or dev flows, but normal durable services should still be
representable as Git-managed YAML.

## Disk Lifecycle Policy

The current policy model is sound and should be kept.

| Case | Effective lifecycle |
| --- | --- |
| Generated root disk with `deletionPolicy: Delete` | Delete the generated `DataVolume` and root PVC when the `ComputeInstance` is deleted. |
| Generated root disk with `deletionPolicy: Retain` | Retain the generated `DataVolume` and root PVC when the `ComputeInstance` is deleted. |
| `existingRootPVC` set | Always retain the referenced PVC. |

The API exposes derived status fields so UI and operators can reason about this
without re-implementing the lifecycle rules:

| Status field | Meaning |
| --- | --- |
| `rootDiskSource` | `Generated` or `ExistingPVC`. |
| `rootDiskManaged` | Whether Crossplane created the root disk resource. |
| `rootDiskRetainedOnDelete` | Whether deleting the `ComputeInstance` will leave the root disk behind. |

These fields are derived from existing spec. They do not introduce a second
source of truth.

UI wording should avoid Kubernetes internals where possible:

| UI label | API meaning |
| --- | --- |
| Delete disk with VM | generated disk and `deletionPolicy: Delete` |
| Keep disk after VM deletion | generated disk and `deletionPolicy: Retain` |
| Use existing disk | `existingRootPVC`, always retained |

For safety, the UI should show a destructive confirmation when a generated disk
will be deleted with the VM.

## Backup, Snapshot, And Restore

Backup and restore should be separate resources from `ComputeInstance`.

Reasoning:

- backup and restore are operations, not stable VM desired state;
- each run needs status, timestamps, artifacts, and failure details;
- GitOps is a poor fit for one-shot operations embedded in long-lived spec
  fields;
- restore should be able to create a new stopped VM or PVC without mutating the
  original VM request.

`ComputeInstance` should keep only backup policy metadata:

```yaml
spec:
  backup:
    enabled: true
    schedule: daily
    retention: 168h
```

Actual backup and restore executions should use separate resources:

- `ComputeInstanceBackup`: one backup request and its resulting artifact
  status.
- `ComputeInstanceBackupSchedule`: one recurring policy that creates
  controller-owned CronJobs. Each CronJob run creates a one-shot
  `ComputeInstanceBackup`.
- `ComputeInstanceRestore`: one restore request and its resulting restored PVC
  or stopped VM status.

The existing cadence CronJobs can remain for compatibility while the
API-managed schedule path gains operational history.

### ComputeInstanceBackup API

MVP decision: model `ComputeInstanceBackup` as a one-shot resource. Recurring
policy is represented by `ComputeInstanceBackupSchedule`, which creates one
Kubernetes CronJob. Each CronJob execution creates a normal
`ComputeInstanceBackup`, so per-run history stays in the one-shot API.

Proposed MVP shape:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceBackup
metadata:
  name: debian-12-lan-20260609
  namespace: vm-workloads
spec:
  targetRef:
    name: debian-12-lan
  mode: StoppedSnapshot
  powerPolicy: RequireStopped
  retention: 168h
```

Field intent:

| Field | MVP meaning |
| --- | --- |
| `targetRef.name` | Same-namespace `ComputeInstance` to back up. |
| `mode` | `StoppedSnapshot` for a stopped CSI snapshot, or `OnlineSnapshot` for a crash-consistent CSI snapshot while the VMI remains running. |
| `powerPolicy` | `RequireStopped` refuses running VMs. `AutoStopStart` stops a running VM, takes a stopped snapshot, and restores the running desired state afterward. `SnapshotOnly` is valid only with `OnlineSnapshot`. |
| `retention` | Velero TTL: `24h`, `168h`, `672h`, or `2160h`. |

`powerPolicy: RequireStopped` remains the safest manual default because it
requires an operator to stop the VM first. `powerPolicy: AutoStopStart` is for
explicit maintenance-window requests where short VM downtime is acceptable.

Supported `powerPolicy` values:

| Value | Meaning |
| --- | --- |
| `RequireStopped` | Refuse backup unless the VM is already stopped. MVP default. |
| `AutoStopStart` | Stop the VM if a VMI exists, back it up, and restart it when the desired power state was `Running`. |
| `SnapshotOnly` | Keep the VMI running and take a crash-consistent CSI snapshot. Valid only with `mode: OnlineSnapshot`. |

Future `powerPolicy` values can be added later:

| Value | Meaning |
| --- | --- |
| `GuestFreeze` | Freeze/thaw the guest filesystem through an agent before and after an online snapshot. Later only. |

Proposed status:

```yaml
status:
  phase: Completed
  target:
    name: debian-12-lan
    uid: 0f00...
  rootPVC: debian-12-lan-root
  veleroBackupName: computeinstance-debian-12-lan-20260609
  csiSnapshotCount: 1
  startedAt: "2026-06-09T10:00:00Z"
  completedAt: "2026-06-09T10:03:00Z"
  conditions:
    - type: Ready
      status: "True"
```

Phase values:

| Phase | Meaning |
| --- | --- |
| `Pending` | Request exists but has not started. |
| `Validating` | Target and root PVC are being checked. |
| `Running` | A short-lived backup runner Job is executing the backup workflow. |
| `Completed` | Backup completed and at least one CSI snapshot was verified. |
| `Failed` | Backup failed; `status.conditions` should include the reason. |

Controller behavior for the API MVP:

- verify the target `ComputeInstance` exists in the same namespace;
- verify `status.rootPVC` is non-empty;
- verify the root PVC exists and is `Bound`;
- verify the VM is stopped when `powerPolicy=RequireStopped`;
- create the temporary read-only snapshot source Pod when required by Velero
  CSI snapshot discovery;
- create a Velero `Backup` with `spec.ttl=retention`;
- verify the Velero `Backup` reaches `Completed`;
- verify at least one CSI snapshot was recorded;
- clean up the temporary helper Pod;
- write final artifact names and conditions to status.

Implementation direction:

- near term: keep the existing CronJob/script implementation for compatibility
  while adding `ComputeInstanceBackupSchedule` for API-managed recurring
  backups;
- first API implementation: use a small purpose-built controller that creates a
  short-lived Kubernetes `Job`, reuses the existing helper script, and writes
  `ComputeInstanceBackup.status`;
- schedule API implementation: use a small purpose-built controller that
  creates one Kubernetes `CronJob` per `ComputeInstanceBackupSchedule`; each
  CronJob run creates one `ComputeInstanceBackup`;
- controller-runtime migration: keep shell controllers deployed while a Go
  controller-runtime module reaches parity. `ComputeInstanceBackupSchedule`
  now models the CronJob reconciliation path, and `ComputeInstanceRestore`
  models the safe stopped-restore runner Job path. Keep the shell controllers
  deployed until the Go controller image has been published, wired into GitOps,
  and live parity evidence exists. Use
  `home-server/scripts/build/computeinstance-automation-image-publish.sh` to
  publish the candidate image to Harbor.
- future: move the long-running backup and restore workflow execution to
  Temporal when the platform needs durable retries, richer history, and
  cross-resource workflows.

Do not introduce Argo Workflows, Tekton, or Temporal just to implement the first
backup API. The first version should prove the API shape and safety checks with
the smallest additional control plane.

### ComputeInstanceBackup MVP Implementation Plan

The first implementation should be a small controller plus short-lived runner
Job. This keeps API status management in one place while reusing the existing
backup helper.

```text
ComputeInstanceBackup CR
  -> controller validates target and safety policy
  -> controller creates Job/computeinstance-backup-<name>
  -> Job runs computeinstance-backup.sh with explicit env vars
  -> controller watches Job and Velero Backup result
  -> controller writes ComputeInstanceBackup.status
```

Why this shape:

- the controller owns API status, finalizers, idempotency, and safety checks;
- the Job owns the operational shell steps and logs;
- the existing CronJob/script path can stay in production while the API path is
  tested;
- Temporal can replace the Job execution layer later without changing the user
  facing API.

Controller responsibilities:

- add a finalizer before starting work;
- reject spec mutations after a backup run starts;
- set `status.phase=Validating`;
- verify the same-namespace `ComputeInstance` exists;
- verify `status.rootPVC` is set and the PVC is `Bound`;
- for `RequireStopped`, verify no VMI is running;
- for `AutoStopStart`, allow a running VMI and pass stop/start intent to the
  runner Job;
- for `OnlineSnapshot`, require a running VMI and `powerPolicy=SnapshotOnly`;
- derive a deterministic Velero Backup name from the
  `ComputeInstanceBackup` name;
- create exactly one runner Job for the request;
- set `status.phase=Running` and `status.runnerJobName`;
- watch the Job to completion or failure;
- read the Velero Backup phase and CSI snapshot count;
- set `Completed` only when the Job succeeded, Velero Backup completed, and
  `csiSnapshotCount > 0`;
- set `Failed` with a useful condition reason otherwise;
- keep the Velero Backup artifact after completion;
- delete only controller-owned temporary runner resources.

Runner Job responsibilities:

- run the existing `computeinstance-backup.sh` helper;
- emit normal Kubernetes Pod logs for operator inspection;
- use least-privilege RBAC for the target namespace and Velero Backup access;
- exit non-zero if any helper step fails;
- avoid writing `ComputeInstanceBackup.status` directly.

Runner Job inputs:

| Env var | Value |
| --- | --- |
| `COMPUTEINSTANCE_BACKUP_NAMESPACE` | `metadata.namespace` |
| `COMPUTEINSTANCE_BACKUP_NAME` | `spec.targetRef.name` |
| `COMPUTEINSTANCE_BACKUP_BACKUP_NAME` | Deterministic Velero Backup artifact name |
| `COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED` | `true` for manual API requests, or policy-gated later |
| `COMPUTEINSTANCE_BACKUP_MODE` | `StoppedSnapshot` or `OnlineSnapshot` |
| `COMPUTEINSTANCE_BACKUP_RESTART_AFTER` | `false` for `RequireStopped`, `true` for `AutoStopStart` |
| `COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED` | `true` for `RequireStopped`, `false` for `AutoStopStart` |

The helper and controller both enforce the selected power policy. This keeps
the API-level safety check and the operational script behavior aligned.

Required Kubernetes resources for the first implementation:

| Resource | Purpose |
| --- | --- |
| `ComputeInstanceBackup` XRD | User-facing one-shot backup API. |
| Backup controller `Deployment` | Watches `ComputeInstanceBackup` and manages status. |
| Controller `ServiceAccount` / RBAC | Read `ComputeInstance`, PVC, VMI, Jobs, Pods, Velero Backups; update backup status. |
| Runner `ServiceAccount` / RBAC | Run the existing backup helper with only the namespace and Velero permissions it needs. |
| Runner `Job` | One short-lived execution per `ComputeInstanceBackup`. |
| Script `ConfigMap` or image | Supplies `computeinstance-backup.sh` to the runner. |

First smoke test for the API path:

1. Stop a disposable `ComputeInstance`.
2. Create `ComputeInstanceBackup` with `powerPolicy: RequireStopped`.
3. Wait for `status.phase=Completed`.
4. Verify `status.veleroBackupName`, `status.rootPVC`, and
   `status.csiSnapshotCount`.
5. Verify the runner Job completed.
6. Verify the Velero Backup exists and is `Completed`.
7. Delete the `ComputeInstanceBackup` and confirm the Velero Backup artifact is
   retained.

### ComputeInstanceBackupSchedule API

`ComputeInstanceBackupSchedule` is the API-managed recurring backup path. It
does not execute backups directly. The schedule controller reconciles one
Kubernetes `CronJob` in `computeinstance-automation`, and each CronJob run
creates a one-shot `ComputeInstanceBackup`.

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceBackupSchedule
metadata:
  name: debian-12-lan-weekly
  namespace: vm-workloads
spec:
  targetRef:
    name: debian-12-lan
  mode: StoppedSnapshot
  schedule: weekly
  powerPolicy: AutoStopStart
  retention: 672h
  suspend: false
```

Field intent:

| Field | Meaning |
| --- | --- |
| `targetRef.name` | Same-namespace `ComputeInstance` to back up. |
| `schedule` | Managed cadence: `daily`, `weekly`, or `monthly`. |
| `mode` | Passed through to generated `ComputeInstanceBackup` requests. Defaults to `StoppedSnapshot`. |
| `powerPolicy` | Passed through to generated `ComputeInstanceBackup` requests. |
| `retention` | Passed through to generated `ComputeInstanceBackup` requests. |
| `suspend` | Suspends the generated CronJob without deleting the schedule object. |

Controller behavior:

- validate the target `ComputeInstance` exists;
- map `daily`, `weekly`, and `monthly` to fixed Cron expressions in
  `Asia/Tokyo`;
- create or update one CronJob named from the schedule namespace and name;
- have the CronJob runner create one `ComputeInstanceBackup` per execution;
- keep per-run backup status on the generated `ComputeInstanceBackup`;
- delete the generated CronJob when the schedule object is deleted.

### ComputeInstanceRestore API

MVP decision: restore must not overwrite the production VM or production root
PVC. The default and only MVP path is restore into a different namespace and
create a stopped `ComputeInstance` using `storage.existingRootPVC`.

Proposed MVP shape:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceRestore
metadata:
  name: debian-12-lan-restore-test
  namespace: vm-workloads
spec:
  source:
    backupRef:
      name: debian-12-lan-20260609
  target:
    namespace: vm-workloads-restore
    name: debian-12-lan-restore-test
    power: Stopped
    lan:
      enabled: false
```

Field intent:

| Field | MVP meaning |
| --- | --- |
| `source.backupRef.name` | Same-namespace `ComputeInstanceBackup` to restore from. |
| `target.namespace` | Restore namespace. Must differ from the source VM namespace. |
| `target.name` | Name for the restored `ComputeInstance` and restored root PVC prefix. |
| `target.power` | `Stopped` only in the MVP. |
| `target.lan.enabled` | `false` by default; LAN exposure requires a separate explicit later action. |

Proposed status:

```yaml
status:
  phase: Completed
  source:
    backupName: debian-12-lan-20260609
    veleroBackupName: computeinstance-debian-12-lan-20260609
    image: debian-12
    size: small
    sshUsername: debian
    sshPublicKeySecretName: debian-12-ssh-public-key
  target:
    namespace: vm-workloads-restore
    computeInstanceName: debian-12-lan-restore-test
    rootPVC: debian-12-lan-restore-test-root
    power: Stopped
  veleroRestoreName: debian-12-lan-restore-test-restore
  startedAt: "2026-06-09T11:00:00Z"
  completedAt: "2026-06-09T11:05:00Z"
  conditions:
    - type: Ready
      status: "True"
```

Phase values:

| Phase | Meaning |
| --- | --- |
| `Pending` | Request exists but has not started. |
| `Validating` | Backup, target namespace, and naming safety are being checked. |
| `RestoringPVC` | Velero Restore is running. |
| `CreatingStoppedVM` | Restored PVC exists and the stopped `ComputeInstance` is being created. |
| `Completed` | Restore completed and the stopped VM request exists. |
| `Failed` | Restore failed; `status.conditions` should include the reason. |

Controller behavior for the restore MVP:

- verify `source.backupRef` points to a completed `ComputeInstanceBackup`;
- read image, size, SSH username, and SSH public key Secret name from
  `ComputeInstanceBackup.status.sourceSpec`;
- reject target namespace equal to the source namespace;
- reject target names that already exist for `ComputeInstance`, `PVC`, `VM`,
  `VMI`, or SSH `Service`;
- create or require the target namespace;
- create a Velero `Restore` that restores only the backed-up root PVC, CSI
  snapshot metadata, and SSH public key Secret into the target namespace;
- verify the restored PVC is `Bound`;
- create a stopped `ComputeInstance` in the target namespace with
  `storage.existingRootPVC`;
- verify the generated KubeVirt `VirtualMachine` is present with
  `runStrategy: Halted` and that no matching `VirtualMachineInstance` exists;
- keep LAN exposure disabled by default;
- record the restored PVC, ComputeInstance, and Velero Restore names in status.

Out of scope for MVP:

- restoring over the source namespace;
- replacing an existing production root PVC;
- automatic power-on after restore;
- restoring multiple disks;
- restoring application-level consistency from inside the guest.

## Image And Size Catalog

The current enum-based `image` and `size` fields are good for the MVP because
they keep the UI simple and prevent unsupported combinations.

Current limitation: image and size mappings are split between the XRD enum,
Composition template logic, and the VM catalog manifests. This is acceptable
for four images and three sizes, but it will become awkward when the platform
adds more VM types.

Near-term approach:

- keep `spec.image` as an enum;
- keep `spec.size` as an enum;
- document catalog entries in `../reference/platform.md` and
  `../reference/virtualization.md`;
- keep KubeVirt `VirtualMachineClusterInstancetype` as the size implementation;
- add images only after they pass smoke tests.

Medium-term catalog options:

| Option | Pros | Cons |
| --- | --- | --- |
| Keep enum only | Simple UI, strong validation, easy docs | Requires XRD/Composition edits for every image or size |
| `VMImage` resource | UI can list live catalog entries; image metadata can live in Kubernetes | More API surface and validation logic |
| `VMSize` resource | UI can list CPU/memory/disk defaults from Kubernetes | More API surface; must coordinate with KubeVirt instancetypes |

Recommended sequence:

1. Keep enum for the next phase.
2. Add status fields and docs so UI has enough read-model data.
3. Introduce `VMImage` only when image count or metadata becomes too large for
   a simple enum.
4. Introduce `VMSize` only when users need more than small, medium, and large,
   or when quota/cost display requires structured size metadata.

Possible future `VMImage` shape:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: VMImage
metadata:
  name: debian-12
spec:
  datasource:
    namespace: vm-images
    name: debian-12-genericcloud-amd64
  os: Debian
  version: "12"
  defaultUser: debian
  capabilities:
    cloudInit: true
    ssh: true
```

Possible future `VMSize` shape:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: VMSize
metadata:
  name: small
spec:
  instancetype: vm-standard-small
  cpu: "1"
  memory: 1Gi
  defaultRootDisk: 16Gi
```

These should not be introduced until the UI or catalog maintenance pain is
real.

## UI And Self-Service

The target user experience is a small portal that can create and manage VM
requests without exposing raw KubeVirt resources.

Minimum useful UI fields:

- name;
- namespace or project;
- image;
- size;
- root disk size;
- disk deletion behavior;
- SSH public key Secret reference;
- LAN SSH exposure enabled or disabled;
- power state;
- backup enabled, schedule, and retention.

Minimum useful UI status:

- phase;
- VM readiness;
- SSH readiness;
- LAN IP;
- SSH command;
- root PVC;
- root disk source;
- whether disk is deleted with VM;
- restart required;
- backup policy and latest backup status when available.

Recommended creation modes:

| Mode | Flow | Use case |
| --- | --- | --- |
| GitOps PR | Portal creates a Git change; Flux applies it | Durable production or home services |
| Direct API | Portal creates the resource through the Kubernetes API | Lab, disposable dev VMs, demos |

The production default should be GitOps PR creation because it preserves review,
history, rollback, and the current repository ownership model.

Direct API creation is still valuable for dev workflows, especially when paired
with vCluster or temporary namespaces.

The long-term workflow engine direction is Temporal, but the portal should not
depend on Temporal for its first release. The first portal should create GitOps
PRs and display Kubernetes status. Later, it can show Temporal workflow history
for backup, restore, app deployment, and other platform operations.

### Portal GitOps PR Flow

The first production portal should create pull requests, not mutate the live
cluster directly.

```text
Portal form
  -> render ComputeInstance / ComputeInstanceBackup / ComputeInstanceRestore YAML
  -> create Git branch
  -> commit the generated manifest under home-server/gitops/workloads
  -> open GitHub pull request
  -> GitHub Actions validate the YAML and policy rules
  -> operator reviews and merges
  -> Flux reconciles the merged state
```

Production UI permissions should therefore be GitHub-oriented:

- read allowed templates and catalogs from the repository;
- write branches and PRs;
- show validation results from GitHub Actions;
- show live status from Kubernetes as read-only data.

The portal should not need write access to production Kubernetes for normal
durable workloads.

For `ComputeInstanceBackup`, a GitOps PR can create a one-shot backup request.
That is auditable but slower. A later portal can add a privileged "run now"
button only after RBAC, approval, and power interruption semantics are clear.

For `ComputeInstanceRestore`, GitOps PR is the safest default because restore
creates new storage and VM resources. The UI must clearly show that MVP restore
targets a separate namespace and creates a stopped VM.

### Portal Direct API Flow

Direct Kubernetes API creation is allowed only for development or disposable
workflows.

```text
Portal form
  -> Kubernetes API create/update
  -> disposable namespace only
  -> quota/admission/TTL policies enforce cleanup and blast radius
```

Direct API mode must be fenced by policy:

- allowed namespaces are explicitly marked disposable;
- production namespaces such as `vm-workloads` are read-only or GitOps-only;
- ResourceQuota and LimitRange exist before enabling the mode;
- TTL or owner cleanup exists for test VMs;
- backup and restore direct API actions remain disabled until their controller
  semantics are proven.

### Initial Portal Scope

Recommended portal sequence:

1. YAML generator for `ComputeInstance`.
2. GitHub PR creation for `ComputeInstance`.
3. Read-only status dashboard for `ComputeInstance`.
4. YAML generator for `ComputeInstanceBackup`.
5. GitHub PR creation for `ComputeInstanceBackup`.
6. YAML generator and GitHub PR creation for safe
   `ComputeInstanceRestore`.
7. Direct API mode only for disposable dev namespaces.

## Tool Roles

| Tool | Role |
| --- | --- |
| Crossplane | Owns the platform API and composes KubeVirt/CDI/Service resources. |
| Flux | Applies durable desired state from Git. |
| Crossview | Debugs Crossplane relationships, composition output, and readiness. |
| vCluster Platform | Provides tenant or dev cluster management, not VM lifecycle ownership. |
| KubeVirt Manager | Inspects and debugs lower-level KubeVirt resources. |
| Future Temporal | Durable workflow engine for backup, restore, app deploy, and other platform operations once simple controllers are not enough. |
| Future portal | Main self-service UI for VM, DB, app, and environment requests. |

Crossview and KubeVirt Manager are operator tools. They are useful for debugging
but should not become the primary developer portal.

vCluster Platform is useful for tenant-like Kubernetes environments. It should
not own `ComputeInstance` unless a future tenant cluster needs its own nested
platform API.

The future portal should create high-level platform resources such as
`ComputeInstance`, `ComputeInstanceBackup`, and `ComputeInstanceRestore`.

## Implementation Order

Recommended order:

1. Document next-phase design in this file.
2. Add derived disk lifecycle status fields to `ComputeInstance`. Done.
3. Update docs and examples with UI-friendly disk lifecycle wording. Done.
4. Add focused tests for disk lifecycle rendering. Done:
   - generated disk + `Delete`;
   - generated disk + `Retain`;
   - `existingRootPVC`.
5. Keep the legacy cadence backup automation as CronJob/runbook implementation.
6. Design `ComputeInstanceBackup` API shape, status fields, phase model, and
   controller contract. Done in this design note.
7. Keep the first `ComputeInstanceBackup` implementation simple: a small
   controller or Job launcher that reuses the existing helper script and writes
   status.
8. Add `ComputeInstanceBackup` XRD and controller MVP. Done.
9. Add a disposable backup API smoke test before replacing existing scripts.
   Done for the stopped-VM API path.
10. Add `powerPolicy: AutoStopStart` for explicit API-managed stop/start
    backups. Done.
11. Add `ComputeInstanceBackupSchedule` XRD and controller MVP. Done.
12. Design `ComputeInstanceRestore` API shape with separate-namespace stopped
    restore semantics. Done in this design note.
13. Add `ComputeInstanceRestore` XRD and controller MVP. Done.
14. Add controller-runtime scaffold for `ComputeInstanceBackupSchedule`. Done.
15. Add controller-runtime scaffold for `ComputeInstanceBackup` and
    `ComputeInstanceRestore`. Done for the backup runner Job contract, restore
    runner Job contract, and stopped-restore safety checks.
16. Add the Go controller image publish path. Done with the `ko`-based build
    helper.
17. Wire the Go controller into GitOps as the production controller. Done with
    `replicas: 1`, a digest-pinned Harbor image, and a Harbor pull secret.
18. Run live parity against the shell controller before switching traffic. Done
    for labeled `ComputeInstanceBackupSchedule` CronJob generation and labeled
    `ComputeInstanceRestore` runner Job generation. The production path now
    runs through the Go controller; the shell Deployments remain at
    `replicas: 0` for rollback.
19. Revisit `VMImage` and `VMSize` resources when enum maintenance becomes
   painful.
20. Start portal design with a YAML generator, then GitOps PR creation as the
    production flow and direct API creation as the dev flow.
21. Revisit Temporal after the simple API path proves the data model and the
    platform has more than one long-running operation type.

## Open Questions

- Should retained generated disks keep the same name forever, or should a
  future restore flow rename cloned disks by default?
- Should `ComputeInstanceBackup` support `StopAndRestart`, or should all
  user-created backup requests require the VM to be stopped indefinitely?
- Should the first simple API implementation be a controller that runs the
  current script directly, or a controller that creates short-lived Kubernetes
  Jobs?
- Which platform operation should trigger the move to Temporal: backup/restore
  history, app deployment workflows, database lifecycle workflows, or a unified
  portal activity log?
- Should restore target namespaces be created automatically, or must they exist
  before the restore request is accepted?
- How should the portal discover allowed namespaces and SSH key Secrets?
- How should the portal authenticate to GitHub, and should it create PRs as a
  bot account or as the logged-in user?
- Should quota/cost display come from vCluster Platform, Kubernetes
  ResourceQuota, or a future platform-specific catalog?
