# Cloudflare Tunnel + Traefik

Public ingress is designed to use Cloudflare for external TLS termination and
Traefik for in-cluster HTTP routing.

## Initial Flow

```text
home-lab.kanadome.com
  -> Cloudflare HTTPS
  -> Cloudflare Tunnel
  -> cloudflared Pods
  -> http://traefik.traefik.svc.cozy.local
  -> tenant-root/home-lab-status
```

Tailscale private ingress remains separate.

## Current GitOps State

Active:

- `gitops/ingress/traefik`
- `apps/networking/home-lab-status.yaml`

Active:

- `gitops/ingress/cloudflared`
- `secrets/cloudflared`

## Cloudflare Setup

Create a new remotely managed tunnel in Cloudflare Zero Trust.

Suggested values:

```text
tunnel name: home-cloud-public
public hostname: home-lab.kanadome.com
service type: HTTP
service URL: traefik.traefik.svc.cozy.local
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
kubectl get ingress -n tenant-root home-lab-status
kubectl get pods -n cloudflared
```

External check:

```bash
curl -I https://home-lab.kanadome.com
```

## Private Traefik Entry

Traefik is also exposed inside the tailnet:

```text
hostname: traefik-internal.taild5011b.ts.net
tailscale IP: 100.102.131.96
```

For the private smoke route, create a Cloudflare DNS-only A record:

```text
name: home-lab.internal
type: A
content: 100.102.131.96
proxy status: DNS only
```

Traefik requests the TLS certificate for
`home-lab.internal.kanadome.com` with ACME DNS-01 and the Cloudflare API token
stored in `secrets/traefik`.

Additional private Traefik hosts:

```text
name: argocd.internal
type: A
content: 100.102.131.96
proxy status: DNS only
service: argocd/argocd-server:80
```
