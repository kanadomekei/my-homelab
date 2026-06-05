# Operations

Run commands from `/home/kanadome/my-cozystack` unless otherwise noted.

## Environment

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/talosconfig
```

## Health Checks

```bash
kubectl get nodes -o wide
kubectl get hr -A
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded -o wide
kubectl get storageclass
kubectl get ingress -A -o wide
```

## Application Exposure

Use these URL and resource conventions:

| Scope | URL pattern | Resource |
| --- | --- | --- |
| Public app | `xxx.kanadome.com` | Traefik `IngressRoute` on `web` |
| Private app | `xxx.internal.kanadome.com` | Traefik `IngressRoute` |
| Knative app | `<service>-<namespace>.kanadome.com` | Knative `Service` |

Public apps enter through Cloudflare Tunnel and Traefik. Private apps enter
through Tailscale and Traefik. Knative apps enter through Cloudflare Tunnel,
Traefik, and the internal Kourier Service.

New normal app routes should default to the `apps` namespace. Keep
`tenant-root` only for existing Cozystack-owned resources that have not been
migrated yet.

## Ingress Monitoring

Critical ingress components:

- `cloudflared`: external Cloudflare Tunnel connector for public traffic.
- `traefik`: shared router for public and private HTTP traffic.
- Traefik ACME storage and Cloudflare DNS-01 token: required for private
  wildcard certificate renewal.

Alerting resources are managed in:

- `home-server/gitops/ingress/cloudflared/monitoring.yaml`
- `home-server/gitops/ingress/traefik/monitoring.yaml`

Check them with:

```bash
kubectl get vmservicescrape,vmrule -n cloudflared
kubectl get vmservicescrape,vmrule -n traefik
```

## LINSTOR Checks

```bash
kubectl exec -n cozy-linstor deploy/linstor-controller -- linstor node list
kubectl exec -n cozy-linstor deploy/linstor-controller -- linstor storage-pool list
```

Expected storage pool:

- Pool name: `data`
- Driver: `ZFS`
- Nodes: `talos-70c40`, `talos-1bf2c`, `talos-e39bb`

## Dashboard

Open:

```text
https://dashboard.192.168.11.240.sslip.io/
```

To retrieve the root tenant API token:

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d
```

Do not commit the token.
