# Plain Talos Observability Overlay

This overlay adapts the LGTM observability GitOps base for the plain Kubernetes
cluster.

It replaces current-cluster assumptions in the LGTM values ConfigMap:

- `global.clusterDomain: cluster.local`
- persistent storage classes set to `ceph-block`

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/observability
```
