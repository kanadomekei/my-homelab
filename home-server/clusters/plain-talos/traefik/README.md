# Plain Talos Traefik Overlay

This overlay adapts the Traefik GitOps base for the plain Kubernetes cluster.

It is not included by `../kustomization.yaml` yet. Include it only after the
replacement-cluster secret plan is ready, because the Traefik chart values refer
to:

```text
traefik/traefik-cloudflare-api-token
```

ACME persistence should use the Ceph-backed `ceph-block` StorageClass.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/traefik
```
