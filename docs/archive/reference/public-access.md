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

## VM Exposure

Standard KubeVirt VM access uses Cilium LB IPAM and L2 announcements for LAN
addresses.

| Use | Mechanism | Status |
| --- | --- | --- |
| Persistent LAN SSH | `Service/type: LoadBalancer` with Cilium L2 | Standard path; `debian-12-lan` uses a `vm-lan` IP |
| Operator access | `virtctl ssh` / `virtctl port-forward` | Supported for local administration |
| Disposable fallback | `Service/type: NodePort` | Kept only for smoke tests and debugging |
| Public internet access | Cloudflare Tunnel or bastion | Future path; do not expose raw SSH directly without an access boundary |

For KubeVirt masquerade VMs, do not use `kubectl port-forward svc/<vm-ssh>`.
Kubernetes port-forward connects to `localhost:<port>` inside the
virt-launcher Pod network namespace, not to the guest VM service. Use
`virtctl ssh`, `virtctl port-forward`, NodePort, LoadBalancer, or a bastion
path instead.

The Cilium L2 path is now the standard LAN exposure mechanism. The 2026-06-08
canary proved that VM SSH works through Cilium LB IPAM and L2 announcements,
including VM stop/start and disk persistence checks. The permanent baseline
disables kube-proxy through Talos machine configuration and points Cilium at
the local KubePrism endpoint, `localhost:7445`.

The production VM LAN range is `192.168.11.240-192.168.11.249` and is managed
by `gitops/infrastructure/network/cilium-l2`. The router DHCP scope must
exclude this range; Git can reserve it for Cilium but cannot enforce the router
DHCP setting. The first GitOps-managed VM request is
`ComputeInstance/vm-workloads/debian-12-lan`; its SSH IP is auto-assigned from the
`vm-lan` pool.

Platform services that should be reachable only from the local network use the
separate Cilium LB IPAM range `192.168.11.230-192.168.11.239`.

| Service | DNS name | LAN IP | Exposure |
| --- | --- | --- | --- |
| Harbor | `harbor.lan.kanadome.com` | `192.168.11.230` | Cilium `LoadBalancer`, TLS |

`harbor.lan.kanadome.com` may be managed in Cloudflare DNS so cert-manager can
use Cloudflare DNS-01 for Let's Encrypt certificates. It points at a private
LAN address and should not be proxied through Cloudflare.

```bash
dev/scripts/smoke/cilium-l2-vm-canary.sh check
dev/scripts/ops/talos-kube-proxy-mode.sh

VM_IP="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.lanIP}')"
ssh -i ~/.ssh/id_ed25519 "kanadome@${VM_IP}"
```

## Management Boundary

Git tracks:

- `cloudflare-tunnel` namespace;
- `home-lab-cloudflared` Deployment;
- `home-lab-tunnel-token` ExternalSecret.

Cloudflare tracks:

- DNS records;
- Tunnel public hostname ingress rules;
- Cloudflare Access policies.

Use `cf` from the Nix dev shell for Cloudflare API checks (see
`../runbooks/dev-shell.md` for login and `CLOUDFLARE_ACCOUNT_ID`):

```bash
nix develop -c cf auth whoami
nix develop -c cf tunnels list --tun-types cfd_tunnel --is-deleted=false
nix develop -c python dev/scripts/ops/cloudflare-inventory.py
```

Confirm the remote configuration before changing fallback rules, especially
wildcard routes.

Last checked remote tunnel state:

- `Home-lab` is healthy.
- Fallback is `http_status:404`.
- No `traefik`, `cozy.local`, or `svc.cozy.local` origin service exists in the
  `Home-lab` tunnel config.
- Stale down tunnel candidates exist: `accounting-app` and `my-tunnel`.

The `cf` login may not have permission to read Access applications or DNS
records; `cf auth scopes` shows what it was granted. If Access or DNS inventory returns `403`,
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
