# Current State

Checked on 2026-06-06.

## Cluster

- Cluster name: `home-cloud`
- Platform: plain Talos Linux + Kubernetes
- Kubernetes: v1.34.3
- Talos: v1.12.6
- Cluster domain: `cluster.local`

| Node | Role | IP |
| --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` |
| `talos-1bf2c` | worker | `192.168.11.3` |
| `talos-e39bb` | worker | `192.168.11.11` |

## Networking

- CNI: Cilium
- kube-proxy: retained
- Hubble: intentionally not installed
- Public ingress target: Cloudflare Tunnel to Traefik
- Private ingress target: Tailscale to Traefik

## Storage

- Target storage: Rook/Ceph
- Default StorageClass: `ceph-block`
- OSD target: `/dev/nvme0n1p5` labeled `r-osd-data` on all three nodes
- Ceph status: `HEALTH_OK`
- OSDs: 3 up/in
- PGs: `active+clean`

## GitOps

- Flux owns platform infrastructure under `home-server/gitops`.
- Argo CD owns application resources under `home-server/apps`.
- Avoid double ownership of the same Kubernetes object.
