# Plain Talos Kite Overlay

This overlay adapts the current Kite GitOps base for the future plain
Kubernetes cluster.

It replaces the active SQLite PVC storage class with `ceph-block` and keeps the
existing SOPS-managed Kite runtime secret. Before final rebuild, decide whether
to reuse that secret or rotate it for the replacement cluster.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/kite
```
