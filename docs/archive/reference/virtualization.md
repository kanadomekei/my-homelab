# Virtualization

This page records the virtualization design and current state. Use
`../runbooks/virtualization.md` for health checks, smoke tests, VM snapshot
operations, and vendored manifest updates.

## Components

| Component | Current Version | Managed By |
| --- | --- | --- |
| KubeVirt | `v1.8.3` | Flux Kustomizations with vendored upstream manifests |
| Containerized Data Importer | `v1.65.0` | Flux Kustomizations with vendored upstream manifests |
| KubeVirt Manager | `v1.5.4` bundled manifest | Flux Kustomization |
| Kata Containers | `3.26.0` | Talos system extension plus GitOps-managed `RuntimeClass/kata` |
| Standard VM Catalog | Debian 12, Ubuntu 24.04, Fedora 44 cloud images and small/medium/large instance types | Flux Kustomization |
| ComputeInstance API | `platform.kanadome.com/v1alpha1` | Crossplane Composition |
| VM Workloads | `ComputeInstance/vm-workloads/debian-12-lan` | Flux Kustomization |

KubeVirt Manager is exposed at:

```text
https://kubevirt-manager.kanadome.com
```

## Storage

The default VM storage class is `ceph-block`.

VM image imports and VM root disks must explicitly use
`volumeMode: Filesystem` with `ceph-block`. Validation showed that defaulting
to block volume mode caused the CDI importer to fail while opening
`/dev/cdi-block-volume`. Filesystem mode keeps the RBD-backed PVC mounted as a
filesystem for CDI import and KubeVirt disk image use.

Reusable catalog image imports also request immediate binding with
`cdi.kubevirt.io/storage.bind.immediate.requested: "true"`. `ceph-block` uses
`WaitForFirstConsumer`, which is appropriate for VM root disks but leaves a
standalone catalog `DataVolume` pending unless CDI is told to bind it
immediately.

The standard VM image catalog is managed in:

```text
../../k8s/control-plane/services/compute/vm-catalog/standard
```

The catalog images are exposed as CDI `DataSource` objects in `vm-images`:

| ComputeInstance image | Catalog DataSource |
| --- | --- |
| `debian-12` | `debian-12-genericcloud-amd64` |
| `ubuntu-24.04` | `ubuntu-24-04-noble-cloudimg-amd64` |
| `fedora-44` | `fedora-44-cloud-base-amd64` |
| `nixos-26.05` | `nixos-26-05-cloudinit-amd64` |

New VMs should clone from those `DataSource` objects instead of importing
public HTTP images repeatedly. Debian, Ubuntu, and Fedora are imported from
public cloud image URLs. NixOS is generated with the `nixos-26.05` nixpkgs
branch from
`../../dev/scripts/build/nixos-26-05-computeinstance.nix` and uploaded to CDI with
`../../dev/scripts/build/nixos-computeinstance-image-upload.sh`.

The current GitOps-managed standard VM workload is tracked as a
`ComputeInstance` in:

```text
../../k8s/resources/vms/production
```

Git stores the user-facing VM request and the input public SSH key Secret. Crossplane
generates the concrete KubeVirt `VirtualMachine`, cloud-init `Secret`, and SSH
`Service`. Generated resources should not be committed back to Git.

The production VM LAN pool is `192.168.11.240-192.168.11.249` and is tracked
in `../../k8s/infrastructure/network/cilium-l2`. The router DHCP scope must
exclude that range. `debian-12-lan` currently uses auto assignment from that
pool.

The disposable standard VM examples remain in:

```text
../../docs/archive/examples/standard-vm
```

The Crossplane ComputeInstance API is tracked in:

```text
../../k8s/control-plane/services/compute/computeinstance
```

It exposes the first self-service VM abstraction:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstance
spec:
  image: debian-12
  size: small
  storage:
    root: 16Gi
    deletionPolicy: Delete
  access:
    ssh:
      username: kanadome
      publicKeySecretRef:
        name: kanadome-ssh-public-key
    lan:
      enabled: true
      ipMode: Auto
  power: Running
```

`ComputeInstance` supports Debian 12, Ubuntu 24.04, Fedora 44, and NixOS 26.05
standard VMs from the catalog. It creates a KubeVirt `VirtualMachine`,
cloud-init `Secret`, and SSH `LoadBalancer` Service. Those generated resources
are owned by Crossplane, not Flux. The SSH public key Secret must be in the
same namespace as the `ComputeInstance`.

Future Kairos, bootable-container, and App VM ideas are intentionally kept out
of the current production API until their artifact and lifecycle behavior is
validated. The deferred design and validation plan is tracked in
`../../design/compute/vm-future-directions.md`.

For new VMs, `storage.root` creates a fresh root `DataVolume` and PVC from the
catalog `DataSource`. `storage.deletionPolicy` makes the root disk lifecycle
explicit:

- `Delete`: delete the generated root disk with the VM request;
- `Retain`: keep the generated root disk after the VM request is deleted.

For migrations or recovery, `storage.existingRootPVC` can attach an existing
same-namespace bootable PVC instead:

```yaml
spec:
  storage:
    existingRootPVC: debian-12-lan-root
    deletionPolicy: Retain
```

When `existingRootPVC` is set, the generated KubeVirt `VirtualMachine` does not
include `dataVolumeTemplates`; its `rootdisk` volume references the existing PVC
with `persistentVolumeClaim.claimName`. That existing PVC is external to the
`ComputeInstance` lifecycle and is retained when the `ComputeInstance` is
deleted.

The status fields intended for a future UI/API are `phase`, `rootPVC`,
`diskDeletionPolicy`, `rootDiskSource`, `rootDiskManaged`,
`rootDiskRetainedOnDelete`, `vmReady`, `sshReady`, `restartRequired`,
`backupEnabled`, `backupSchedule`, `backupRetention`, `lanIP`, and
`sshCommand`. `rootDiskRetainedOnDelete` is the operator-facing answer to
"will this disk remain if I delete the VM request?". `sshReady` means the LAN
Service has a LoadBalancer IP; it does not replace an actual SSH login test.

Day-2 lifecycle operations use `spec.power` as the source of truth. The helper
`../../dev/scripts/ops/computeinstance-lifecycle.sh` wraps stop, start, planned restart,
and stopped resize operations so operators do not need to hand-roll
`kubectl patch` sequences. CPU/memory size changes are applied through
`spec.size` and should be followed by a planned restart when KubeVirt reports
`restartRequired=true`. Root disk resize is only considered managed when the
root disk was generated by the `ComputeInstance`; `existingRootPVC` disks remain
external storage assets.

Cross-namespace clones from `vm-images` require RBAC in the source namespace.
The catalog grants `vm-workloads/default` read access to catalog
`DataSource`, `VolumeCloneSource`, and source PVC objects, plus `create` on
`datavolumes/source`. Other workload namespaces need an equivalent RoleBinding
before CDI will allow the clone.

Direct KubeVirt VM manifests should set a unique, stable MAC address on the primary
interface. During validation, a Debian VM that received a different generated
MAC after stop/start left the guest NIC down and SSH did not return.
The `ComputeInstance` path avoids hand-managing those lower-level manifests for
normal workloads. The persistent `debian-12-lan` VM uses
`ComputeInstance.spec.storage.existingRootPVC` to retain the original root PVC
from the earlier VM request migration.

`ComputeInstance` supplies explicit NoCloud network data for `enp1s0` DHCP and
writes a systemd-networkd config from cloud-init `bootcmd`. Debian, Ubuntu,
Fedora, and the generated NixOS image should all receive the SSH user and DHCP
config through cloud-init, but each image must pass the ComputeInstance smoke
test before being treated as production-ready. Existing migrated disks may have
a cached NoCloud instance id and may not reapply cloud-init network data;
repair those offline with `virtctl guestfs` as documented in
`../runbooks/virtualization.md`.

Current standard image validation:

| Image | Smoke test | Verified |
| --- | --- | --- |
| `ubuntu-24.04` | `ubuntu-24-04-test` | cloud-init user, SSH through Cilium LoadBalancer, DHCP, Ceph `Filesystem` root PVC clone |
| `fedora-44` | `fedora-44-test` | cloud-init user, SSH through Cilium LoadBalancer, DHCP, Ceph `Filesystem` root PVC clone |
| `nixos-26.05` | `nixos-26-05-test` | generated image upload, cloud-init user, SSH through Cilium LoadBalancer, DHCP, Ceph `Filesystem` root PVC clone |

Ceph RBD CSI snapshots are available through
`VolumeSnapshotClass/ceph-block`, and Velero has CSI support enabled. VM disk
snapshot backups are controlled by `ComputeInstance.spec.backup` metadata and
runbooks for now; automatic Velero `Schedule` generation is not implemented
yet.

Do not treat a running VM disk snapshot as application-consistent. Stop the VM
before taking a manual CSI snapshot backup of its PVC namespace.

A disposable stopped-VM drill has been tested:

| Item | Value |
| --- | --- |
| Backup | `manual-kubevirt-vm-pvc-20260607131129` |
| Restore | `manual-kubevirt-vm-pvc-20260607131129-restore` |
| Velero CSI snapshots | `1/1` completed |
| Restored VM object | `restore-smoke`, stopped |
| Restored PVC data check | `kubevirt-vm-pvc-ok` |

## Kata Containers

Kata Containers with Cloud Hypervisor requires the Talos `kata-containers`
system extension on every node. This is not a Kubernetes-only change.

The schematic is tracked at:

```text
../../dev/bootstrap/plain-talos/kata-containers-schematic.yaml
```

The Image Factory schematic ID is:

```text
3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298
```

The Talos `v1.12.6` installer image for this cluster is:

```text
factory.talos.dev/metal-installer/3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298:v1.12.6
```

The three physical nodes were rolled one at a time with that generated installer
image. The Hyper-V worker `talos-hyperv-a6` does not have the extension. The
Kubernetes `RuntimeClass/kata` is managed by GitOps.

## Vendored Manifests

KubeVirt, CDI, and KubeVirt Manager manifests are vendored into Git so Flux can
apply them from the repository without depending on remote YAML at
reconciliation time.

Tracked manifest areas:

- `gitops/infrastructure/virtualization/kubevirt/operator`
- `gitops/infrastructure/virtualization/kubevirt/instance`
- `gitops/infrastructure/virtualization/cdi/operator`
- `gitops/infrastructure/virtualization/cdi/instance`
- `k8s/control-plane/ui/kubevirt-manager`
- `k8s/control-plane/services/compute/vm-catalog/standard`

Use `../runbooks/virtualization.md` when updating these manifests.
