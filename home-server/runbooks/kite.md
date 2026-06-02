# Kite

Kite is installed by Flux in the `kite` namespace.

## Access

```text
https://kite.taild5011b.ts.net/
```

Initial user setup is done from the landing page. Anonymous full-admin access is
disabled.

## Status

```bash
kubectl get helmrelease -n kite kite
kubectl get pods -n kite
kubectl get pvc -n kite
kubectl get ingress -n kite kite-tailscale -o wide
```

## Notes

- Kite runs with broad Kubernetes RBAC so it can manage cluster resources.
- Access is intentionally exposed only through Tailscale.
- SQLite persistence uses the `replicated` StorageClass and `Recreate`
  deployment strategy to avoid ReadWriteOnce mount conflicts.
