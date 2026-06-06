# Argo CD

Argo CD is the application control plane.

## Check

```bash
kubectl -n argocd get pods
kubectl -n argocd get applications.argoproj.io
```

## Access

```text
https://argocd.internal.kanadome.com
```

## Boundary

- Platform services belong to Flux.
- App resources belong to Argo CD.
- Avoid double ownership.
