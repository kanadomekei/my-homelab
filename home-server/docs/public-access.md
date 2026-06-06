# Public Access

Public endpoints are exposed through the Cloudflare Tunnel named `Home-lab`.
The in-cluster `cloudflared` Deployment is managed by GitOps, but the public
hostname ingress rules are remote-managed in Cloudflare.

## Current Endpoints

| Hostname | Origin service |
| --- | --- |
| `kite.kanadome.com` | `http://kite.kite-system.svc.cluster.local:8080` |
| `kite.home-lab.kanadome.com` | `http://kite.kite-system.svc.cluster.local:8080` |
| `hubble.kanadome.com` | `http://hubble-ui.kube-system.svc.cluster.local:80` |
| `ceph.kanadome.com` | `http://rook-ceph-mgr-dashboard.rook-ceph.svc.cluster.local:7000` |
| `kubevirt-manager.kanadome.com` | `http://kubevirt-manager.kubevirt-manager.svc.cluster.local:8080` |

## Management Boundary

Git tracks:

- `cloudflare-tunnel` namespace;
- `home-lab-cloudflared` Deployment;
- `home-lab-tunnel-token` ExternalSecret.

Cloudflare tracks:

- DNS records;
- Tunnel public hostname ingress rules;
- Cloudflare Access policies.

Use `wrangler` from the Nix dev shell for Cloudflare API checks:

```bash
nix develop -c wrangler whoami
nix develop -c wrangler tunnel list
```

The tunnel may still contain legacy fallback hostnames. Confirm the remote
configuration before deleting fallback rules, especially wildcard routes.

## Health Check

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```
