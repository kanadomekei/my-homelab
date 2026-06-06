# Access

## Public

Public applications should use:

```text
https://<name>.kanadome.com
```

Traffic path:

```text
Cloudflare -> Cloudflare Tunnel -> Traefik -> Service
```

## Private

Private applications should use:

```text
https://<name>.internal.kanadome.com
```

Traffic path:

```text
Tailscale -> Traefik -> Service
```

## Current Internal URLs

Keep this list current as services are reintroduced:

| Service | URL |
| --- | --- |
| Argo CD | `https://argocd.internal.kanadome.com` |
| Kite | `https://kite.internal.kanadome.com` |
| LGTM Grafana | `https://lgtm-grafana.internal.kanadome.com` |
