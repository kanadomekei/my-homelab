# Cloudflare Tunnel + Traefik

Public ingress is designed to use Cloudflare for external TLS termination and
Traefik for in-cluster HTTP routing.

## Initial Flow

```text
public-smoke.kanadome.com
  -> Cloudflare HTTPS
  -> Cloudflare Tunnel
  -> cloudflared Pods
  -> http://traefik.traefik.svc.cluster.local
  -> tenant-root/public-smoke
```

Tailscale private ingress remains separate.

## Current GitOps State

Active:

- `gitops/ingress/traefik`
- `apps/networking/public-smoke.yaml`

Active:

- `gitops/ingress/cloudflared`
- `secrets/cloudflared`

## Cloudflare Setup

Create a new remotely managed tunnel in Cloudflare Zero Trust.

Suggested values:

```text
tunnel name: home-cloud-public
public hostname: public-smoke.kanadome.com
service type: HTTP
service URL: traefik.traefik.svc.cluster.local
```

Cloudflare should provide a tunnel token. This is the only required secret for
the initial setup.

## Required Secret

Create a local unencrypted Secret manifest:

```bash
kubectl create secret generic cloudflared-tunnel-token \
  --namespace cloudflared \
  --from-literal=TUNNEL_TOKEN='REPLACE_WITH_TUNNEL_TOKEN' \
  --dry-run=client \
  -o yaml > home-server/secrets/cloudflared/cloudflared-tunnel-token.enc.yaml
```

Encrypt it:

```bash
SOPS_AGE_KEY_FILE=/home/kanadome/.config/sops/age/keys.txt \
  sops --encrypt --in-place home-server/secrets/cloudflared/cloudflared-tunnel-token.enc.yaml
```

After encryption, confirm the raw token is not visible:

```bash
rg 'REPLACE_WITH_TUNNEL_TOKEN|eyJ' home-server/secrets/cloudflared
```

## Checks

```bash
kubectl get helmrelease -n traefik traefik
kubectl get pods -n traefik
kubectl get ingress -n tenant-root public-smoke
kubectl get pods -n cloudflared
```

External check:

```bash
curl -I https://public-smoke.kanadome.com
```
