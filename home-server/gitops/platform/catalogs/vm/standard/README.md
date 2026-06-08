# Standard VM Catalog

This directory manages reusable KubeVirt standard VM inputs.

## Image Catalog

`vm-images/debian-12-genericcloud-amd64` imports a pinned Debian 12 genericcloud
qcow2 image into a CDI `DataVolume` and exposes it through a CDI `DataSource`.
Workload VMs should clone from that `DataSource` instead of importing the same
HTTP image repeatedly.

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

`clone-rbac.yaml` grants `vm-workloads/default` permission to read the catalog
`DataSource`, `VolumeCloneSource`, and source PVC, plus `create` on the CDI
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
