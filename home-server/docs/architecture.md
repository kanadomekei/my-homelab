# Architecture

## Hardware

The cluster currently uses three mini PCs with one NVMe disk per node.

| Node | IP | Role | Notes |
| --- | --- | --- | --- |
| `talos-70c40` | `192.168.11.10` | control plane | Main node |
| `talos-1bf2c` | `192.168.11.3` | worker | GMKtec node |
| `talos-e39bb` | `192.168.11.11` | worker | GMKtec node |

## Network

Current active Kubernetes and LINSTOR traffic uses the `192.168.11.0/24` LAN.

| Purpose | Current value |
| --- | --- |
| Kubernetes API endpoint | `https://192.168.11.10:6443` |
| Dashboard host | `dashboard.192.168.11.240.sslip.io` |
| Cozystack API host | `api.192.168.11.240.sslip.io` |
| MetalLB pool | `192.168.11.240-192.168.11.250` |
| Pod CIDR | `10.244.0.0/16` |
| Service CIDR | `10.96.0.0/16` |
| Cozystack join CIDR | `100.64.0.0/16` |

The intended future improvement is to move storage replication traffic to the 2.5Gbps private network `10.0.0.0/24`.

## Storage

Each 512GB NVMe was partitioned by Talos during reinstall:

| Partition | Purpose | Approximate size |
| --- | --- | --- |
| `EPHEMERAL` | Talos/Kubernetes ephemeral data | 129GB |
| `r-linstor-data` | LINSTOR backing device | 365GB raw partition |

LINSTOR uses a ZFS-backed storage pool named `data` on each node.

StorageClasses:

- `replicated`: default, LINSTOR placement count `2`
- `local`: LINSTOR placement count `1`

