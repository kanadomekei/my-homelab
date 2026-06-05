# Plain Talos Observability Overlay

This overlay adapts the current LGTM observability GitOps base for the future
plain Kubernetes cluster.

It replaces current-cluster assumptions in the LGTM values ConfigMap:

- `global.clusterDomain: cluster.local`
- persistent storage classes set to `ceph-block`

The active current-cluster base still uses `cozy.local` and LINSTOR-backed
`replicated` storage. Keep this overlay scoped to the replacement-cluster
target.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/observability
```
