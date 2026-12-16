# Cloudflare Access Inventory

Use this monthly and after changing public endpoints.

Cloudflare is split across two control planes:

- GitOps manages the in-cluster `cloudflared` Deployment and its Vault-backed
  token Secret.
- Cloudflare remote config manages DNS, Tunnel ingress rules, and Access
  policies.

```bash
cd /home/kanadome/prod/my-homelab
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
```

## In-Cluster Tunnel

```bash
kubectl -n cloudflare-tunnel get deploy,pods,externalsecret,secret
```

Expected:

- `home-lab-cloudflared` is `2/2`;
- `home-lab-tunnel-token` ExternalSecret is `Ready=True`.

## Remote Tunnel Inventory

```bash
nix develop -c cf auth whoami
nix develop -c cf tunnels list --tun-types cfd_tunnel --is-deleted=false
nix develop -c python dev/scripts/ops/cloudflare-inventory.py
```

Expected Home-lab tunnel:

- ID: `f6e5f285-9614-4bcc-afc6-36d8b65b1145`;
- name: `Home-lab`;
- status: `healthy`;
- fallback: `http_status:404`;
- no `traefik`, `cozy.local`, or `svc.cozy.local` origin service.

Current Home-lab ingress:

| Hostname | Origin service |
| --- | --- |
| `kite.home-lab.kanadome.com` | `http://kite.kite-system.svc.cluster.local:8080` |
| `kite.kanadome.com` | `http://kite.kite-system.svc.cluster.local:8080` |
| `hubble.kanadome.com` | `http://hubble-ui.kube-system.svc.cluster.local:80` |
| `ceph.kanadome.com` | `http://rook-ceph-mgr-dashboard.rook-ceph.svc.cluster.local:7000` |
| `kubevirt-manager.kanadome.com` | `http://kubevirt-manager.kubevirt-manager.svc.cluster.local:8080` |
| `*.knative.kanadome.com` | `http://kourier.kourier-system.svc.cluster.local:80` |
| `flux.kanadome.com` | `http://flux-operator.flux-system.svc.cluster.local:9080` |

Known stale tunnel candidates:

| Tunnel | Status | Recorded ingress |
| --- | --- | --- |
| `accounting-app` | `down` | `loglass-intern.kanadome.com -> http://localhost:8080` |
| `my-tunnel` | `down` | `svelte-app.kanadome.com -> http://localhost:5176` |

Do not delete stale tunnels until DNS records and any non-homelab usage are
confirmed.

## Access Policies

The `cf` login can list tunnels, but may not have Cloudflare Access read
permission (`cf auth scopes` shows the granted scopes). If `cloudflare-inventory.py` prints a `403` for Access
apps, use the Cloudflare Zero Trust dashboard or a token with Access read
permission and record:

- app name;
- domain;
- allowed identity providers;
- allowed users/groups/emails;
- session duration;
- whether service-token access exists.

Public admin surfaces should have Cloudflare Access enabled:

- `flux.kanadome.com`;
- `ceph.kanadome.com`;
- `kubevirt-manager.kanadome.com`;
- `hubble.kanadome.com`;
- `kite.kanadome.com`.

## Endpoint Check

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://flux.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for every listed URL.
