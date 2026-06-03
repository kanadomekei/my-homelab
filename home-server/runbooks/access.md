# Access

Internal service URLs are routed through Traefik and are reachable only from
devices connected to the tailnet.

Cloudflare DNS has a DNS-only wildcard record:

```text
*.internal.kanadome.com -> 100.102.131.96
```

Do not commit retrieved passwords or tokens to Git.

## URLs

| Service | URL | Login |
| --- | --- | --- |
| Argo CD | `https://argocd.internal.kanadome.com` | `admin` |
| Cozystack Grafana | `https://grafana.internal.kanadome.com` | `admin` |
| LGTM Grafana | `https://lgtm-grafana.internal.kanadome.com` | `admin` |
| Cozystack Dashboard | `https://dashboard.internal.kanadome.com` | token |
| Kite | `https://kite.internal.kanadome.com` | app user |
| Traefik Dashboard | `https://traefik.internal.kanadome.com/dashboard/` | none |

## Credentials

Argo CD initial admin password:

```bash
kubectl get secret -n argocd argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

Cozystack Grafana admin password:

```bash
kubectl get secret -n tenant-root grafana-admin-password \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

LGTM Grafana admin password:

```bash
kubectl get secret -n observability lgtm-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Cozystack Dashboard token:

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d; echo
```

Kite users are managed by Kite itself. Initial user setup is done from the
landing page. If the password is lost, reset the Kite application user.

Traefik Dashboard is currently protected only by tailnet access and has no
application-level authentication.
