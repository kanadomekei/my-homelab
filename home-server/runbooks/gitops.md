# GitOps

Flux owns platform infrastructure under `home-server/gitops`.

Argo CD owns application resources under `home-server/apps`.

## Check Flux

```bash
kubectl -n flux-system get kustomization,helmrelease
kubectl -n flux-system get sources
```

## Check Argo CD

```bash
kubectl -n argocd get applications.argoproj.io
```

## Ownership Rule

Do not manage the same Kubernetes object from both Flux and Argo CD.
