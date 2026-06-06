# Rook/Ceph Target

This directory is the target storage stack for the plain Talos + Kubernetes
cluster.

The plain Talos rebuild uses this target stack with real node-local OSD
partitions.

## Safety Defaults

- HelmReleases are `suspend: true`.
- `useAllDevices` is `false`.
- Target devices are explicit and use `/dev/disk/by-partlabel/r-osd-data`.
- Avoid `ceph` in GPT partition labels. `ceph-volume` treats partitions whose
  label contains `ceph` as legacy ceph-disk devices and rejects them.

Before enabling this target:

1. Confirm the selected OSD partition on every node is still `/dev/nvme0n1p5`.
2. Set the operator HelmRelease to `suspend: false`.
3. Reconcile the operator and confirm CRDs exist.
4. Set the cluster HelmRelease to `suspend: false`.
5. Confirm `ceph-block` provisions PVCs and becomes the only default class.

## Selected OSD Target

Live Talos inventory checked on 2026-06-06:

| Node | Current partition | Size | Current content | Target label for Rook |
| --- | --- | ---: | --- | --- |
| `talos-70c40` | `/dev/nvme0n1p5` | 365 GB | BlueStore | `r-osd-data` |
| `talos-1bf2c` | `/dev/nvme0n1p5` | 365 GB | BlueStore | `r-osd-data` |
| `talos-e39bb` | `/dev/nvme0n1p5` | 365 GB | BlueStore | `r-osd-data` |

All three nodes have been relabeled and consumed by Rook/Ceph.

Current rebuild status checked on 2026-06-06:

- `rook-ceph-osd-0` is running on `talos-70c40`.
- `rook-ceph-osd-1` is running on `talos-e39bb`.
- `rook-ceph-osd-2` is running on `talos-1bf2c`.
- Ceph has 3 monitors in quorum (`a,b,c`) and 3 OSDs up/in.
- Ceph health is `HEALTH_OK`; all placement groups are `active+clean`.
- `rook-ceph.rbd.csi.ceph.com` CSI controller and node plugins are running.
- A disposable `ceph-block` PVC smoke test succeeded and printed
  `ceph-smoke-ok`.

## Intended StorageClasses

| StorageClass | Backend | Intended use |
| --- | --- | --- |
| `ceph-block` | RBD | Default PVCs, databases, Garage, KubeVirt disks |

CephFS and RGW are intentionally disabled initially. Add them only when a
specific workload needs RWX or Ceph object buckets.
