# Rook/Ceph Target

This directory is the target storage stack for the future plain Talos +
Kubernetes cluster.

It is intentionally not referenced by the current `home-server/kustomization.yaml`.
The current cluster still runs the disposable `rook-ceph-poc`, where Ceph OSDs
sit on LINSTOR-backed PVCs. This target directory is for the replacement cluster
or an approved rebuild window.

## Safety Defaults

- HelmReleases are `suspend: true`.
- `useAllDevices` is `false`.
- Target devices are explicit and use `/dev/disk/by-partlabel/ceph-osd-data`.
- No current `r-linstor-data` path is referenced directly.

Before enabling this target:

1. Confirm the selected OSD partition on every node is still `/dev/nvme0n1p5`.
2. Confirm all required LINSTOR data has been migrated or intentionally
   discarded.
3. Wipe the old `r-linstor-data` ZFS partition and relabel it to
   `ceph-osd-data`.
4. Set the operator HelmRelease to `suspend: false`.
5. Reconcile the operator and confirm CRDs exist.
6. Set the cluster HelmRelease to `suspend: false`.
7. Confirm `ceph-block` provisions PVCs and becomes the only default class.

## Selected OSD Target

Live Talos inventory checked on 2026-06-06:

| Node | Current partition | Size | Current content | Target label for Rook |
| --- | --- | ---: | --- | --- |
| `talos-70c40` | `/dev/nvme0n1p5` | 365 GB | ZFS / `r-linstor-data` | `ceph-osd-data` |
| `talos-1bf2c` | `/dev/nvme0n1p5` | 365 GB | ZFS / `r-linstor-data` | `ceph-osd-data` |
| `talos-e39bb` | `/dev/nvme0n1p5` | 365 GB | ZFS / `r-linstor-data` | `ceph-osd-data` |

These partitions are not safe for Ceph today. They are selected as the
production OSD target only for the replacement cluster or an approved in-place
rebuild after LINSTOR data has been migrated and the partitions have been
wiped.

## Intended StorageClasses

| StorageClass | Backend | Intended use |
| --- | --- | --- |
| `ceph-block` | RBD | Default PVCs, databases, Garage, KubeVirt disks |

CephFS and RGW are intentionally disabled initially. Add them only when a
specific workload needs RWX or Ceph object buckets.
