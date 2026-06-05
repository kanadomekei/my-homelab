# Plain Talos Bootstrap Plan

This directory records the target bootstrap shape for a future plain Talos +
Kubernetes cluster.

It is not used by the current cluster. The current cluster still uses:

```text
home-server/bootstrap/talm/
home-server/bootstrap/cozystack/
```

Do not run destructive Talos operations from this directory. Treat this as a
design checkpoint until a replacement cluster or rebuild window exists.

## Target

```text
Plain Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
  -> KubeVirt/CDI self-managed
  -> Traefik
  -> Tailscale
  -> Garage
  -> Argo CD / Flux with explicit boundaries
```

## What Changes From Current Cozystack

| Area | Current | Target |
| --- | --- | --- |
| Talos image | `ghcr.io/cozystack/cozystack/talos:v1.12.6` | Plain Talos installer or image-factory build |
| Cluster domain | `cozy.local` | `cluster.local` |
| Storage | LINSTOR / DRBD / ZFS | Rook/Ceph |
| Storage device | `r-linstor-data` ZFS partition | Dedicated Ceph OSD partition or disk |
| VM control plane | Cozystack-managed KubeVirt/CDI | Self-managed KubeVirt/CDI |
| VM workloads | Direct KubeVirt manifests | Direct KubeVirt manifests |
| App namespace | Mixed, including `tenant-root` | Dedicated namespaces such as `apps`, `garage`, `observability`, `vm` |
| GitOps bootstrap | Cozystack Flux plus Argo CD apps | Explicit Flux/Argo CD split |

## Rebuild Gate

Do not rebuild the current nodes until all gates pass:

1. Velero restore tests cover critical namespaces and PVC data.
2. Garage image artifacts are recoverable.
3. Rook/Ceph has been validated on disposable storage or a separate cluster.
4. The Ceph OSD target is chosen and explicitly approved.
5. The `r-linstor-data` wipe/reassignment plan is reviewed.
6. KubeVirt/CDI self-managed skeleton renders and has been tested in a
   disposable cluster.
7. Current public/private ingress URLs have a rollback plan.

## Profile

`cluster-profile.yaml` is an operator-facing plan, not an applyable Talos
machine config. It captures target decisions that should later be translated
into Talos machine config patches or an installer image-factory input.

The current Talos chart has substantial Cozystack-specific logic. Do not mutate
that chart into the plain target in place. Create a separate bootstrap path and
retire the Cozystack path only after the replacement cluster is verified.

