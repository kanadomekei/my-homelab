# VM Future Directions

This note records VM directions that are intentionally not part of the current
`ComputeInstance` MVP. The current production path stays focused on standard
KubeVirt VMs from cataloged OS images. Kairos, bootable-container VMs, and App
VMs should be treated as future experiments until the validation items here are
resolved.

## Current Baseline

The current supported VM product is `ComputeInstance`:

- creates standard KubeVirt VMs from cataloged CDI `DataSource` objects;
- supports Debian 12, Ubuntu 24.04, Fedora 44, and generated NixOS 26.05;
- injects SSH users and keys through generated cloud-init;
- exposes SSH through a Cilium L2 LoadBalancer Service;
- supports generated root disks and `existingRootPVC`;
- has stopped-VM backup, schedule, and safe restore APIs.

This is the foundation to keep stable while exploring other VM image models.
Future variants should either extend the catalog behind `ComputeInstance`, or
use separate APIs if their lifecycle differs enough from standard VMs.

## Candidate VM Types

| Type | Source | Runtime shape | Primary value | MVP status |
| --- | --- | --- | --- | --- |
| Standard VM | Debian, Ubuntu, Fedora, or other qcow2 cloud image | KubeVirt VM with cloud-init | Familiar IaaS VM behavior | Supported |
| NixOS VM | NixOS configuration or flake rendered with `nixos-generators` | KubeVirt VM from generated qcow2 | Reproducible VM image build | Supported as catalog image |
| Kairos VM | Kairos immutable OS or bootable container artifact | KubeVirt VM booting an immutable OS image | OCI-oriented OS lifecycle and immutable node model | Not validated |
| App VM | App source built into an OCI image by Railpack or Nixpacks | Standard guest OS running a container runtime and the app image | VM isolation with PaaS-like app deployment | Not validated |

## Standard VM

Standard VM remains the first-class MVP.

The desired flow is:

```text
ComputeInstance
  -> Crossplane Composition
  -> CDI clone from catalog DataSource
  -> KubeVirt VirtualMachine
  -> Cilium LoadBalancer Service for SSH
```

This path should stay small and predictable. It is the right place for normal
Ubuntu, Debian, Fedora, and NixOS instances that users expect from an IaaS
service.

Validation already done:

- CDI clones from catalog `DataSource` objects into `ceph-block`;
- VM root disks use `volumeMode: Filesystem`;
- cloud-init creates the requested SSH user;
- guest networking comes up through DHCP;
- SSH works through the Cilium LoadBalancer IP;
- disk lifecycle supports generated `Delete`, generated `Retain`, and
  `existingRootPVC`.

## NixOS VM

NixOS VM is a variant of Standard VM, not a separate API yet.

The build flow is:

```text
NixOS config / flake
  -> nixos-generators -f kubevirt
  -> qcow2 image
  -> CDI DataVolume upload
  -> DataSource in vm-images
  -> ComputeInstance image enum
```

This fits the current catalog model because the output is still a bootable VM
disk image. The main difference is that the image is built internally instead
of imported from a public cloud image URL.

Important constraints:

- the generated guest must support cloud-init NoCloud;
- `/bin/bash` compatibility is useful because common cloud-init snippets assume
  it exists;
- OpenSSH and systemd-networkd should be enabled in the image;
- each generated NixOS catalog image must pass the normal ComputeInstance smoke
  test before being considered stable.

Future questions:

- whether to keep one blessed NixOS catalog image or allow per-user flakes;
- whether image generation should run in CI, a cluster Job, or a dedicated
  image-builder service;
- how to sign, tag, and retain generated VM artifacts in Harbor.

## Kairos VM

Kairos is a future experiment for immutable OS lifecycle. The key idea is to
treat the VM operating system as an artifact that can be built, versioned, and
possibly distributed through an OCI-oriented workflow.

The desired direction is:

```text
Kairos config / bootable container input
  -> bootable VM artifact
  -> CDI import or upload
  -> KubeVirt VirtualMachine
```

This is not yet proven in this cluster. The open question is not "can KubeVirt
boot a disk image"; KubeVirt can boot disk images. The open question is whether
the Kairos container/image workflow can produce an artifact that is practical
for CDI and stable for day-2 VM operations.

Validation items:

- determine the exact Kairos artifact format to use for KubeVirt:
  - qcow2;
  - raw disk image;
  - ISO installer flow;
  - another bootable artifact;
- verify whether a Kairos container image can be converted into that artifact
  without manual host-side steps;
- verify CDI can import or upload the artifact into `ceph-block` with
  `volumeMode: Filesystem`;
- verify KubeVirt boots the artifact with the current machine type, disk bus,
  and network interface settings;
- verify first-boot config, SSH key injection, hostname, and DHCP behavior;
- verify whether cloud-init is the right injection mechanism or whether Kairos
  needs its own config mechanism;
- verify update and rollback behavior:
  - replace image and recreate VM;
  - in-guest immutable OS update;
  - retained PVC with OS state;
- decide whether Kairos belongs behind the same `ComputeInstance.image` enum or
  needs a separate API.

Initial recommendation:

- do not add Kairos to the main `ComputeInstance` API until one manual
  KubeVirt boot test succeeds;
- start with a single disposable Kairos VM artifact in `vm-images`;
- keep all Kairos manifests under examples or experiments until backup,
  restore, and SSH behavior are understood.

## Bootable Container And KubeVirt/CDI Boundary

"Bootable container" should not be treated as equivalent to "container workload"
inside Kubernetes.

For the VM platform, KubeVirt needs a bootable disk or bootable installation
path. CDI can import or clone storage artifacts, but the running VM still boots
from a PVC-backed disk.

The boundary to prove is:

```text
OCI image or bootable-container source
  -> reproducible bootable disk artifact
  -> CDI DataVolume / DataSource
  -> KubeVirt root PVC
```

If the artifact cannot be expressed as a stable disk image or installable
medium, it should not be exposed as a VM catalog item.

Design rule:

- Git should contain the desired VM request and image catalog metadata;
- Harbor may store OCI inputs or generated artifacts;
- CDI should own the import/upload into Kubernetes storage;
- Crossplane should consume only stable catalog entries, not ad hoc conversion
  steps.

## App VM

App VM is a future PaaS-like mode where users provide app source code, but the
platform runs it inside a VM boundary.

The most realistic first design is:

```text
app source
  -> Railpack or Nixpacks
  -> OCI app image in Harbor
  -> standard VM image with container runtime
  -> VM boots and pulls/runs the app image
```

This should not be confused with booting the app image as the OS. The MVP
should keep the operating system and the application image separate:

- OS image: a known VM image with container runtime and a small agent;
- app image: OCI image built by Railpack or Nixpacks;
- startup: cloud-init or a guest agent pulls and runs the app image;
- exposure: Cilium LoadBalancer, Cloudflare Tunnel, or a future ingress/proxy
  layer publishes the app.

Why this is more realistic:

- Railpack and Nixpacks produce application container images, not complete VM
  operating system images;
- KubeVirt expects a bootable disk for the guest OS;
- separating OS lifecycle from app lifecycle makes upgrades and rollback easier;
- the same app image can later run on Knative, Kubernetes, or a VM.

Validation items:

- choose the guest OS image for App VM;
- decide the container runtime: containerd, Docker, Podman, or systemd-nspawn;
- verify VM boot, image pull from Harbor, and app process supervision;
- verify secret injection into the guest;
- verify log collection from inside the VM;
- verify health check and restart behavior;
- decide HTTP exposure model:
  - Cloudflare Tunnel per app;
  - shared reverse proxy;
  - VM LoadBalancer service;
  - future platform ingress layer;
- decide whether App VM should be part of `ComputeInstance` or a separate
  higher-level API.

Initial recommendation:

- do not put App VM directly into `ComputeInstance` yet;
- create a future `AppInstance` or `Application` API that may choose VM,
  Kubernetes, or serverless as the runtime;
- let `ComputeInstance` remain an infrastructure VM API.

## API Shape Options

There are two reasonable API paths.

### Option A: Extend ComputeInstance

Example:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstance
spec:
  image: kairos-...
```

This is appropriate only if the result behaves like a normal VM:

- one bootable root disk;
- normal SSH and networking;
- normal backup and restore;
- normal start/stop/delete behavior.

### Option B: Separate APIs

Examples:

```yaml
kind: ImmutableComputeInstance
```

or:

```yaml
kind: AppInstance
```

This is better when the lifecycle differs:

- app image rebuilds;
- OS image rollouts;
- guest agent involvement;
- custom config injection;
- different backup semantics;
- different publish/route semantics.

Current decision:

- keep `ComputeInstance` standard-VM-only;
- include NixOS because it still produces a normal KubeVirt qcow2 image;
- evaluate Kairos and App VM separately before exposing them in the main API;
- unify the user experience later through UI/portal rather than forcing all
  runtime models into one Kubernetes kind too early.

## Technical Validation Plan

### Phase 1: Preserve Current Stable Path

- keep standard `ComputeInstance` smoke tests passing;
- keep backup and restore behavior stable;
- keep catalog image imports reproducible;
- document every new image as a catalog entry.

### Phase 2: Kairos Disposable Boot Test

- build or obtain one Kairos KubeVirt-compatible artifact;
- import/upload it into `vm-images`;
- create one disposable KubeVirt VM or `ComputeInstance`-like example;
- verify boot, DHCP, SSH, shutdown, restart, and deletion;
- record whether cloud-init or Kairos config handles first boot.

Exit criteria:

- VM reaches running state;
- SSH login works;
- guest gets LAN/DHCP networking;
- root PVC can be snapshotted after stopping;
- rebuild/reimport process is documented.

### Phase 3: App VM Disposable Test

- build one sample app with Railpack or Nixpacks;
- push the image to Harbor;
- boot a standard VM with container runtime;
- have cloud-init or a guest service pull and run the image;
- expose one HTTP endpoint on LAN;
- verify logs and restart behavior.

Exit criteria:

- app image can be built reproducibly;
- VM can pull from Harbor;
- app starts after VM boot without manual SSH steps;
- app can be updated by changing image tag/digest;
- publishing path is clear.

### Phase 4: API Decision

After the disposable tests, decide:

- whether Kairos is just another `ComputeInstance.image` catalog entry;
- whether App VM needs a new `AppInstance` API;
- whether image builds belong in CI, cluster Jobs, or a dedicated builder;
- how Harbor repositories should be organized for VM artifacts and app images;
- whether Temporal is needed for long-running image build, backup, restore, and
  publish workflows.

## Current Status

| Area | Status |
| --- | --- |
| Standard VM | Supported |
| NixOS VM | Supported as generated catalog image |
| Kairos VM | Design recorded, no live validation yet |
| Bootable container to KubeVirt | Boundary identified, no artifact pipeline yet |
| App VM | Design recorded, no live validation yet |
| Railpack/Nixpacks | Candidate app image builders only, not wired into VM lifecycle |

## Next Action When Resuming VM Work

When VM work resumes, the next non-disruptive task is to run a disposable
Kairos artifact test outside the production `ComputeInstance` API. Do not change
the stable ComputeInstance schema until the artifact, CDI import, first boot,
SSH, networking, and backup implications are proven.
