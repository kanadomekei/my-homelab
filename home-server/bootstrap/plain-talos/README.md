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
| App namespace | Mixed, including `tenant-root` | Dedicated namespaces such as `apps`, `observability`, `vm` |
| GitOps bootstrap | Cozystack Flux plus Argo CD apps | Explicit Flux/Argo CD split |

## Rebuild Gate

Do not rebuild the current nodes until all gates pass:

1. Velero restore tests cover critical namespaces and PVC data.
2. Required image artifacts are recoverable from Ceph RGW or another temporary source.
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

## GitOps Overlay

The future cluster manifests live under:

```text
home-server/clusters/plain-talos/
```

This overlay is not included from the current cluster root and must not be
applied to the existing Cozystack cluster. It is a replacement-cluster bootstrap
checkpoint for:

- portable `apps` and `vm` namespaces;
- Rook/Ceph as the target storage layer;
- self-managed KubeVirt/CDI;
- CDI scratch storage on `ceph-block`.

Garage is not part of this target. The replacement cluster should use Rook/Ceph
for block storage and, when object storage is required, Ceph RGW.

Render and scan it with:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The scan fails if rendered manifests contain legacy assumptions such as
`tenant-root`, Cozystack app APIs, `svc.cozy.local`, or LINSTOR StorageClasses.
It checks both Kubernetes fields such as `storageClassName: replicated` and
Helm values such as `storageClass: replicated`.

For repository-side validation in GitHub, run:

```text
Actions -> Validate platform migration
```
