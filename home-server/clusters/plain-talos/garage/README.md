# Plain Talos Garage Overlay

This overlay adapts the Garage GitOps base for the plain Kubernetes cluster.

It is not included by `../kustomization.yaml` yet. Include it only after:

1. Rook/Ceph is active and `ceph-block` is the intended storage class.
2. Garage secrets and bootstrap credentials have a replacement-cluster plan.
3. The public `garage.kanadome.com` entry is still wanted, or the IngressRoute
   is replaced with an internal-only route.

The base is ordinary Kubernetes/Helm. This overlay keeps Garage on Ceph-backed
storage when Garage is temporarily needed.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/garage
```
