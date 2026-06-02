# GitOps

The cluster has Cozystack's internal Flux installation in the `cozy-fluxcd`
namespace. User-managed home server configuration is synced from:

```text
ssh://git@github.com/kanadomekei/my-cozystack.git
branch: main
path: ./home-server
namespace: home-gitops
```

The GitHub repository is private. Flux uses a read-only GitHub deploy key stored
in the `home-cloud-flux-auth` Secret in the `home-gitops` namespace. The private
key is intentionally not committed to Git.

Check status:

```bash
kubectl get gitrepositories,kustomizations -n home-gitops
kubectl describe gitrepository -n home-gitops home-cloud
kubectl describe kustomization -n home-gitops home-cloud
```

Force reconciliation:

```bash
kubectl annotate gitrepository -n home-gitops home-cloud \
  reconcile.fluxcd.io/requestedAt="$(date +%s)" --overwrite
kubectl annotate kustomization -n home-gitops home-cloud \
  reconcile.fluxcd.io/requestedAt="$(date +%s)" --overwrite
```

Synced resources:

- Cozystack Monitoring CR
- Tailscale dashboard and Grafana ingresses
- LGTM HelmRepository, HelmRelease, values ConfigMap, and Tailscale ingress
- Beyla HelmRelease, values ConfigMap, metrics scrape resources, and Grafana dashboard
- Argo CD HelmRepository, HelmRelease, values ConfigMap, and Tailscale ingress
- Crossplane HelmRepository, HelmRelease, and values ConfigMap
- Velero HelmRepository, HelmRelease, values ConfigMap, and SOPS-encrypted R2 credentials
- Knative Serving, Eventing, and Kourier pinned release manifests
- SOPS-encrypted Kubernetes Secrets under `home-server/secrets/`

Do not sync Talos/talm install files or secrets through this Kustomization.
