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
| Workload path | `home-server/gitops/workloads/vm` |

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

Recommended resource split:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceBackup
metadata:
  name: debian-12-lan-manual-20260609
  namespace: vm-workloads
spec:
  targetRef:
    name: debian-12-lan
  mode: StoppedSnapshot
  retention: 168h
```

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceRestore
metadata:
  name: debian-12-lan-restore-test
  namespace: vm-workloads-restore
spec:
  sourceRef:
    backupName: debian-12-lan-manual-20260609
  restoreAs:
    name: debian-12-lan-restore-test
  power: Stopped
```

MVP behavior for `ComputeInstanceBackup`:

- verify the target `ComputeInstance` reports `status.rootPVC`;
- stop the VM unless it is already stopped;
- create a temporary read-only snapshot source Pod when required;
- create a Velero CSI snapshot backup;
- verify that at least one CSI snapshot completed;
- restore the original power state when requested;
- record backup name, root PVC, schedule, retention, phase, and error reason in
  status.

MVP behavior for `ComputeInstanceRestore`:

- restore into a separate namespace by default;
- keep the restored VM stopped by default;
- avoid exposing the restored VM on LAN unless explicitly requested;
- expose restored PVC and VM names in status.

The existing backup CronJob can remain the operational implementation while the
API shape is designed. A custom controller can come later if status, retries,
and workflow ownership justify it.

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

## Tool Roles

| Tool | Role |
| --- | --- |
| Crossplane | Owns the platform API and composes KubeVirt/CDI/Service resources. |
| Flux | Applies durable desired state from Git. |
| Crossview | Debugs Crossplane relationships, composition output, and readiness. |
| vCluster Platform | Provides tenant or dev cluster management, not VM lifecycle ownership. |
| KubeVirt Manager | Inspects and debugs lower-level KubeVirt resources. |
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
5. Keep backup automation as CronJob/runbook implementation.
6. Design `ComputeInstanceBackup` XRD and status fields.
7. Add a disposable backup API smoke test before replacing existing scripts.
8. Design `ComputeInstanceRestore` only after backup status is useful.
9. Revisit `VMImage` and `VMSize` resources when enum maintenance becomes
   painful.
10. Start portal design with GitOps PR creation as the production flow and
    direct API creation as the dev flow.

## Open Questions

- Should retained generated disks keep the same name forever, or should a
  future restore flow rename cloned disks by default?
- Should `ComputeInstanceBackup` live in the same namespace as the VM, or in a
  central backup namespace with target references?
- Should restore always target a separate namespace by default?
- How should the portal discover allowed namespaces and SSH key Secrets?
- Should quota/cost display come from vCluster Platform, Kubernetes
  ResourceQuota, or a future platform-specific catalog?
