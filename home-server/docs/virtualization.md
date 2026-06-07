# Virtualization

This page records the virtualization design and current state. Use
`runbooks/virtualization.md` for health checks, smoke tests, VM snapshot
operations, and vendored manifest updates.

## Components

| Component | Current Version | Managed By |
| --- | --- | --- |
| KubeVirt | `v1.8.3` | Flux Kustomizations with vendored upstream manifests |
| Containerized Data Importer | `v1.65.0` | Flux Kustomizations with vendored upstream manifests |
| KubeVirt Manager | `v1.5.4` bundled manifest | Flux Kustomization |
| Kata Containers | `3.26.0` | Talos system extension plus GitOps-managed `RuntimeClass/kata` |

KubeVirt Manager is exposed at:

```text
https://kubevirt-manager.kanadome.com
```

## Storage

The default VM storage class is `ceph-block`.

Ceph RBD CSI snapshots are available through
`VolumeSnapshotClass/ceph-block`, and Velero has CSI support enabled. VM disk
snapshot backups are manual for now.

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
../bootstrap/plain-talos/kata-containers-schematic.yaml
```

The Image Factory schematic ID is:

```text
3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298
```

The Talos `v1.12.6` installer image for this cluster is:

```text
factory.talos.dev/metal-installer/3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298:v1.12.6
```

The nodes were rolled one at a time with that generated installer image. The
Kubernetes `RuntimeClass/kata` is managed by GitOps.

## Vendored Manifests

KubeVirt, CDI, and KubeVirt Manager manifests are vendored into Git so Flux can
apply them from the repository without depending on remote YAML at
reconciliation time.

Tracked manifest areas:

- `gitops/virtualization/kubevirt/operator`
- `gitops/virtualization/kubevirt/instance`
- `gitops/virtualization/cdi/operator`
- `gitops/virtualization/cdi/instance`
- `gitops/virtualization/kubevirt-manager`

Use `runbooks/virtualization.md` when updating these manifests.
