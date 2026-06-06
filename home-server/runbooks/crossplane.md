# Crossplane

Crossplane is optional. Use it only if the resource model is clearer than plain
Kubernetes manifests plus GitHub Actions.

## Check

```bash
kubectl -n crossplane-system get pods
kubectl get providers.pkg.crossplane.io
```

Do not introduce Crossplane providers until the ownership boundary is explicit.
