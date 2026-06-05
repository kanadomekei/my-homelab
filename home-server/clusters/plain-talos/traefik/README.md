# Plain Talos Traefik Overlay

This overlay adapts the current Traefik GitOps base for the future plain
Kubernetes cluster.

It is not included by `../kustomization.yaml` yet. Include it only after the
replacement-cluster secret plan is ready, because the Traefik chart values refer
to:

```text
traefik/traefik-cloudflare-api-token
```

The active current-cluster Traefik values use the LINSTOR-backed `replicated`
StorageClass for ACME persistence. This overlay replaces that with `ceph-block`.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/traefik
```
