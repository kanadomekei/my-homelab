# Plain Kubernetes Destructive Rebuild

This runbook is for intentionally reinstalling the three Talos nodes and
rebuilding `home-cloud` as a plain Kubernetes cluster.

## Target

```text
Plain Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
  -> Traefik
  -> Tailscale / Cloudflare Tunnel
  -> Flux / Argo CD
```

## Nodes

| Role | Hostname | IP | Install disk | Ceph OSD target |
| --- | --- | --- | --- | --- |
| control plane | `talos-70c40` | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| worker | `talos-1bf2c` | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| worker | `talos-e39bb` | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

## Local Generated Files

Destructive rebuild uses local, uncommitted files under:

```text
.local/plain-talos-rebuild/
```

These files contain Talos PKI and must not be committed.

## Procedure

1. Generate or update plain Talos machine configs.
2. PXE boot the target node.
3. Select the matching plain Talos install entry.
4. Apply the matching machine config if needed.
5. Bootstrap the control plane.
6. Install Cilium with kube-proxy retained.
7. Install Rook/Ceph and confirm `ceph-block`.
8. Bootstrap GitOps.
9. Restore selected workloads intentionally.

## Current Rook/Ceph Status

Checked on 2026-06-06:

- all three nodes are `Ready`;
- `/dev/nvme0n1p5` is labeled `r-osd-data` on all three nodes;
- `rook-ceph-osd-0` runs on `talos-70c40`;
- `rook-ceph-osd-1` runs on `talos-e39bb`;
- `rook-ceph-osd-2` runs on `talos-1bf2c`;
- Ceph health is `HEALTH_OK`;
- all PGs are `active+clean`;
- `ceph-block` is available as the target StorageClass;
- Cilium is installed with kube-proxy retained;
- Hubble is intentionally not installed.

## Validation

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl get storageclass
```
