# Architecture

## Target Shape

```text
Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
  -> Traefik
  -> Tailscale / Cloudflare Tunnel
  -> Flux / Argo CD
```

## Nodes

The cluster uses three physical nodes on `192.168.11.0/24`.

| Node | Role | IP | Install disk | Ceph OSD partition |
| --- | --- | --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-1bf2c` | worker | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-e39bb` | worker | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

## Storage

Rook/Ceph is the storage foundation. `ceph-block` should be the default
StorageClass for PVCs and VM disks.

Object storage should come from Ceph RGW when needed. Garage is not part of the
long-term target.

## Ingress

Use Traefik as the routing hub.

- Public apps: `*.kanadome.com`
- Private apps: `*.internal.kanadome.com`
- Public path: Cloudflare Tunnel -> Traefik
- Private path: Tailscale -> Traefik

## Ownership

- Flux: platform infrastructure and shared services
- Argo CD: application resources
- GitHub Actions: optional manifest generation through pull requests
