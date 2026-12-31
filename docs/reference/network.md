# Network

Cilium provides Pod networking and replaces kube-proxy. It reaches the Kubernetes
API through Talos KubePrism at `localhost:7445` on each node.

## LAN Addresses

| Range | Use |
| --- | --- |
| `192.168.11.240-249` | VMs. `debian-12-lan`: `192.168.11.240` |

The router's DHCP range must exclude it. Git cannot enforce that. A Service of
type `LoadBalancer` gets an address only with these labels:

```yaml
exposure.kanadome.com/l2: "true"
exposure.kanadome.com/lb-pool: vm-lan
```

The pool and the L2 announcement are in `k8s/core/cilium-config`. To find the
node that answers for an address:

```bash
kubectl -n kube-system get lease | grep l2announce
```

## Public Access

Cloudflare Tunnel `Home-lab` publishes these names. Each one is protected by a
Cloudflare Access login.

| Hostname | Service |
| --- | --- |
| `kite.kanadome.com` | Kubernetes UI |
| `hubble.kanadome.com` | Network flows |
| `ceph.kanadome.com` | Ceph dashboard |
| `kubevirt-manager.kanadome.com` | VM UI |
| `flux.kanadome.com` | Flux status |
| `prometheus.kanadome.com` | Metrics and alerts |
| `grafana.kanadome.com` | Dashboards |

Git holds only the `cloudflared` Deployment. The routes, DNS records and Access
policies live in Cloudflare. `*.kanadome.com` already points at the tunnel, so a
new route is public at once: **create the Access application before the route.**

`scripts/ops/cloudflare-inventory.py` compares the live routes with the expected
ones and is part of the weekly status check. Update `EXPECTED_INGRESS` there when
a route changes.

## Pod Access

`vault`, `monitoring` and `rook-ceph` accept traffic only from the sources in their
`networkpolicy.yaml`. When a new component needs one of them, add it there. To see
what is blocked:

```bash
kubectl -n kube-system exec ds/cilium -c cilium-agent -- \
  hubble observe --verdict DROPPED --last 100
```
