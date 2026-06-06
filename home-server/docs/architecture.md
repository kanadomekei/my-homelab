# Architecture

## Target Shape

```text
Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
```

This document describes the currently installed plain Kubernetes base.

## Nodes

The cluster uses three physical nodes on `192.168.11.0/24`.

| Node | Role | IP | Install disk | Ceph OSD partition |
| --- | --- | --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-1bf2c` | worker | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-e39bb` | worker | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

## Storage

Rook/Ceph is the storage foundation. `ceph-block` should be the default
StorageClass for PVCs.

Object storage should come from Ceph RGW when needed.
