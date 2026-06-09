# Standard VM Catalog

This directory manages reusable KubeVirt standard VM inputs.

## Image Catalog

The catalog imports standard cloud qcow2 images into CDI `DataVolume` objects
and exposes them through CDI `DataSource` objects. Workload VMs should clone
from those `DataSource` objects instead of importing the same HTTP image
repeatedly.

| ComputeInstance image | DataSource | Source |
| --- | --- | --- |
| `debian-12` | `debian-12-genericcloud-amd64` | Debian 12 genericcloud |
| `ubuntu-24.04` | `ubuntu-24-04-noble-cloudimg-amd64` | Ubuntu 24.04 Noble cloud image |
| `fedora-44` | `fedora-44-cloud-base-amd64` | Fedora Cloud Base 44 generic qcow2 |
| `nixos-26.05` | `nixos-26-05-cloudinit-amd64` | NixOS 26.05 generated with `nixos-generators -f kubevirt` |

NixOS is not imported from a public HTTP qcow2. Build it from the repository
configuration with the `nixos-26.05` nixpkgs branch and upload it to the
catalog `DataVolume`:

```bash
home-server/scripts/build/nixos-computeinstance-image-upload.sh
```

The `DataVolume` explicitly sets:

```yaml
volumeMode: Filesystem
```

This is required for the current `ceph-block` environment. Defaulting to block
volume mode caused the CDI importer to fail with `/dev/cdi-block-volume:
Permission denied` during validation.

The catalog `DataVolume` also sets:

```yaml
cdi.kubevirt.io/storage.bind.immediate.requested: "true"
```

This is required because `ceph-block` uses `WaitForFirstConsumer`. A standalone
catalog import has no VM Pod consumer, so the PVC stays `Pending` unless CDI is
told to bind it immediately.

The NixOS catalog entry uses `source.upload` because the qcow2 is generated
locally by Nix. Flux creates the `DataVolume`, `DataSource`, and
`VolumeCloneSource`; the upload script fills the catalog PVC through CDI.

`clone-rbac.yaml` grants `vm-workloads/default` and the provider-kubernetes
compute service account permission to read catalog `DataSource`,
`VolumeCloneSource`, and source PVC objects, plus `create` on the CDI
`datavolumes/source` subresource. CDI requires these source-namespace
permissions before a workload namespace can clone from `vm-images`.

## Instance Types

The cluster-scoped instance types are:

| Name | vCPU | Memory |
| --- | ---: | ---: |
| `vm-standard-small` | 1 | 1Gi |
| `vm-standard-medium` | 2 | 2Gi |
| `vm-standard-large` | 4 | 4Gi |

Use `home-server/examples/standard-vm/debian-12.yaml` as the first VM manifest
template.
