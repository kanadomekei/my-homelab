# Plain Talos Bootstrap

This directory records the bootstrap shape for the plain Talos/Kubernetes
cluster.

## Target

```text
Plain Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
```

## Profile

`cluster-profile.yaml` is an operator-facing plan, not an applyable Talos
machine config. It records the current base-cluster decisions.
