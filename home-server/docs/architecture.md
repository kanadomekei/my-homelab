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
| Public ingress | `*.kanadome.com -> Cloudflare Tunnel -> Traefik` |
| Private ingress | `*.internal.kanadome.com -> Tailscale -> Traefik` |
| Knative domain | `<service>-<namespace>.kanadome.com` |
| Pod CIDR | `10.244.0.0/16` |
| Service CIDR | `10.96.0.0/16` |
| Cozystack join CIDR | `100.64.0.0/16` |

Public traffic enters the cluster through Cloudflare Tunnel and `cloudflared`,
then reaches Traefik on the in-cluster HTTP entrypoint. Private traffic resolves
`*.internal.kanadome.com` to the Traefik Tailscale Service IP
`100.102.131.96` and uses Traefik's HTTPS entrypoint.

Knative uses Kourier internally. Kourier no longer exposes a dedicated MetalLB
LoadBalancer; Traefik forwards Knative public hostnames to
`kourier-system/kourier-internal`.

VMs have two management paths:

- New VM work uses direct KubeVirt `DataVolume` and `VirtualMachine` manifests.
  This keeps UEFI, Secure Boot, image import, and lifecycle settings explicit in
  Git and avoids adding new Cozystack `VMInstance` dependencies.
- Existing Cozystack `VMDisk` and `VMInstance` resources are legacy and should
  be migrated or deleted as part of the longer plain Kubernetes transition.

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
- `ceph-block`: Rook/Ceph RBD class for the current non-production
  PVC-backed PoC

Garage is being introduced as the in-cluster S3-compatible object store for
large platform artifacts, especially Kairos raw/qcow2 images. The initial
deployment is internal-only and backed by `replicated` PVCs:

```text
Garage bucket: kairos-images
  -> Kairos image artifacts
  -> KubeVirt DataVolume imports
```

Cloudflare R2 remains useful for backups and off-cluster artifact copies, but
the preferred first path for Kairos image storage is Garage inside the cluster.

Rook/Ceph has been validated as a disposable PoC on top of LINSTOR-backed PVCs:
basic PVC provisioning, CDI DataVolume import, and a temporary direct KubeVirt
VM on `ceph-block` all worked. This proves the target API path, not the final
storage design. Production Rook/Ceph still requires dedicated OSD devices or
partitions and an explicit LINSTOR retirement plan.
