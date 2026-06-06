# Plain Talos Bootstrap

This directory records the bootstrap shape for the plain Talos/Kubernetes
cluster.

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

## Profile

`cluster-profile.yaml` is an operator-facing plan, not an applyable Talos
machine config. It captures target decisions that should later be translated
into Talos machine config patches or an installer image-factory input.

## GitOps Overlay

The cluster manifests live under:

```text
home-server/clusters/plain-talos/
```

This overlay is the intended shape for the rebuilt cluster:

- portable `apps` and `vm` namespaces;
- Rook/Ceph as the target storage layer;
- self-managed KubeVirt/CDI;
- CDI scratch storage on `ceph-block`.

Garage is not part of this target. The replacement cluster should use Rook/Ceph
for block storage and, when object storage is required, Ceph RGW.
