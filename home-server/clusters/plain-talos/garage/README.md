# Plain Talos Garage Overlay

This overlay adapts the current Garage GitOps base for the future plain
Kubernetes cluster.

It is not included by `../kustomization.yaml` yet. Include it only after:

1. Rook/Ceph is active and `ceph-block` is the intended storage class.
2. Garage secrets and bootstrap credentials have a replacement-cluster plan.
3. The public `garage.kanadome.com` entry is still wanted, or the IngressRoute
   is replaced with an internal-only route.

The current base is already ordinary Kubernetes/Helm, but its active values use
the current LINSTOR-backed `replicated` StorageClass. This overlay replaces
that values ConfigMap with Ceph-backed values.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/garage
```
