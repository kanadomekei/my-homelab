# Kite

Kite is installed by Flux in the `kite` namespace.

## Access

```text
https://kite.internal.kanadome.com/
```

Initial user setup is done from the landing page. Anonymous full-admin access is
disabled.

## Status

```bash
kubectl get helmrelease -n kite kite
kubectl get pods -n kite
kubectl get pvc -n kite
kubectl get ingressroute -n kite kite-private
```

## Notes

- Kite runs with broad Kubernetes RBAC so it can manage cluster resources.
- Access is intentionally exposed only through Tailscale.
- SQLite persistence uses the `replicated` StorageClass and `Recreate`
  deployment strategy to avoid ReadWriteOnce mount conflicts.
