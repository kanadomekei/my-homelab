# Public Access

Public endpoints are exposed through the Cloudflare Tunnel named `Home-lab`.
The in-cluster `cloudflared` Deployment is managed by GitOps, but the public
hostname ingress rules are remote-managed in Cloudflare.

## Current Endpoints

| Hostname | Origin service |
| --- | --- |
| `kite.kanadome.com` | `http://kite.kite-system.svc.cluster.local:8080` |
| `hubble.kanadome.com` | `http://hubble-ui.kube-system.svc.cluster.local:80` |
| `ceph.kanadome.com` | `http://rook-ceph-mgr-dashboard.rook-ceph.svc.cluster.local:7000` |
| `kubevirt-manager.kanadome.com` | `http://kubevirt-manager.kubevirt-manager.svc.cluster.local:8080` |
| `flux.kanadome.com` | `http://flux-operator.flux-system.svc.cluster.local:9080` |
| `prometheus.kanadome.com` | `http://kube-prometheus-stack-prometheus.monitoring.svc.cluster.local:9090` |
| `grafana.kanadome.com` | `http://kube-prometheus-stack-grafana.monitoring.svc.cluster.local:80` |
| `crossview.kanadome.com` | `http://crossview-service.crossview.svc.cluster.local:80` |
| `vcluster.kanadome.com` | `http://loft.vcluster-platform.svc.cluster.local:80` |
| `*.knative.kanadome.com` | `http://kourier.kourier-system.svc.cluster.local:80` |

The tunnel also has a rule for `kite.home-lab.kanadome.com`, but DNS is not
currently configured for that hostname.

The fallback route is `http_status:404`. There is no Traefik fallback route in
the current tunnel configuration.

Prometheus, Grafana, Crossview, and vCluster Platform expose operational
control surfaces and should remain protected by Cloudflare Access policies.

`*.knative.kanadome.com` is routed to Kourier and works over HTTP. HTTPS for
that nested wildcard requires a Cloudflare edge certificate that covers
`*.knative.kanadome.com`, or changing the Knative domain template to use
single-label hosts under `kanadome.com`.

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
nix develop -c python home-server/scripts/cloudflare-inventory.py
```

Confirm the remote configuration before changing fallback rules, especially
wildcard routes.

Last checked remote tunnel state:

- `Home-lab` is healthy.
- Fallback is `http_status:404`.
- No `traefik`, `cozy.local`, or `svc.cozy.local` origin service exists in the
  `Home-lab` tunnel config.
- Stale down tunnel candidates exist: `accounting-app` and `my-tunnel`.

The current Wrangler OAuth token can read tunnels but may not be able to read
Access applications or DNS records. If Access or DNS inventory returns `403`,
use a Cloudflare token with the relevant read permissions or the Zero Trust
dashboard.

## Health Check

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://flux.kanadome.com \
  https://prometheus.kanadome.com \
  https://grafana.kanadome.com \
  https://crossview.kanadome.com \
  https://vcluster.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for public services or `302` when Cloudflare Access redirects
to authentication.

Knative route smoke check:

```bash
curl -sS -H 'Host: <route-host>' http://<route-host>
```

Expected: the Knative service response over HTTP. HTTPS requires Cloudflare edge
certificate coverage for the nested wildcard.
