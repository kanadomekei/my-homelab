# Plain Kubernetes Destructive Rebuild

This runbook is for intentionally destroying the current Cozystack/LINSTOR
cluster and rebuilding the same three Talos nodes as a plain Kubernetes cluster.

## Target

```text
Plain Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
     -> RBD: default PVC and KubeVirt disk storage
     -> RGW: S3-compatible object storage when needed
  -> self-managed KubeVirt/CDI
  -> Traefik
  -> Tailscale
  -> cloudflared
  -> Argo CD / Flux
```

Garage is intentionally not part of the target. Object storage should be
provided by Ceph RGW when required.

## Nodes

| Role | Hostname | IP | Install disk | Ceph OSD target |
| --- | --- | --- | --- | --- |
| control plane | `talos-70c40` | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| worker | `talos-1bf2c` | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| worker | `talos-e39bb` | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

`/dev/nvme0n1p5` currently contains LINSTOR/ZFS data with partition label
`r-linstor-data`. Rebuild treats that data as disposable and reuses the
partition for Ceph.

## Local Generated Files

Destructive rebuild uses local, uncommitted files under:

```text
.local/plain-talos-rebuild/
```

These files contain Talos PKI and must not be committed.

## Procedure

1. Generate plain Talos machine configs.
2. Reset the current nodes into maintenance mode.
3. Apply the new plain Talos machine config with `--insecure`.
4. Bootstrap the control plane.
5. Install Cilium.
6. Bootstrap GitOps from `home-server/clusters/plain-talos`.
7. Wipe or relabel the old LINSTOR partition for Ceph as `ceph-osd-data`.
8. Unsuspend/install Rook/Ceph target.
9. Install self-managed KubeVirt/CDI.
10. Restore selected workloads only.

## Breakage Expected

During this rebuild, the following are expected to disappear until recreated:

- Cozystack dashboard and app CRDs
- `tenant-root`
- LINSTOR-backed PVCs
- old KubeVirt/CDI control plane
- Garage
- existing Traefik/Tailscale/cloudflared endpoints
- current Argo CD and Flux state

## Recovery Boundary

The old cluster is not expected to recover after reset. Recovery means applying
the newly generated Talos config and rebuilding from GitOps.

## 2026-06-06 Worker Reset Finding

Resetting worker nodes with:

```bash
talosctl reset --graceful=false --reboot \
  --system-labels-to-wipe STATE,EPHEMERAL
```

made the workers unreachable through the Talos API. ICMP continued to respond,
but port `50000` was closed and Kubernetes reported the nodes as
`NodeStatusUnknown`.

Treat this as an expected destructive-rebuild failure mode. Do not reset the
last control-plane node until at least one of the following is available:

- physical console access;
- power-cycle access plus a known Talos installer/maintenance boot path;
- IPMI/AMT or another out-of-band management path;
- a prepared USB/ISO reinstall path.

The generated replacement configs are local-only under:

```text
.local/plain-talos-rebuild/nodes/
```

After the node is back in Talos maintenance mode, apply the matching config:

```bash
talosctl apply-config --insecure \
  -e <node-ip> \
  -n <node-ip> \
  -f .local/plain-talos-rebuild/nodes/<node-config>.yaml
```
