# Cloudflare Tunnel + Traefik

Public ingress is designed to use Cloudflare for external TLS termination and
Traefik for in-cluster HTTP routing.

## Public Flow

```text
*.kanadome.com
  -> Cloudflare HTTPS
  -> Cloudflare Tunnel
  -> cloudflared Pods
  -> http://traefik.traefik.svc.cozy.local
  -> Traefik Ingress host rule
  -> Kubernetes Service
```

The Cloudflare Tunnel has a wildcard public hostname route:

```text
*.kanadome.com -> http://traefik.traefik.svc.cozy.local
```

Because of this wildcard route, adding a new public application normally does
not require changing Cloudflare. Add a Kubernetes `Ingress` with
`ingressClassName: traefik` and a `*.kanadome.com` host instead.

The current status page is:

```text
home-lab.kanadome.com
  -> Cloudflare HTTPS
  -> Cloudflare Tunnel
  -> cloudflared Pods
  -> Traefik
  -> tenant-root/home-lab-status
```

Tailscale private ingress remains separate and uses `*.internal.kanadome.com`.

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
public hostname: *.kanadome.com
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

Wildcard route check:

```bash
HOST="auto-check-$(date +%s).kanadome.com"
kubectl create ingress public-auto-check -n tenant-root \
  --class=traefik \
  --rule="$HOST/*=home-lab-status:80"
curl -I "https://$HOST"
kubectl delete ingress -n tenant-root public-auto-check
```

Expected result:

```text
Before creating the Ingress: 404
After creating the Ingress: 200
After deleting the Ingress: 404
```

## Adding Applications

Public applications should use one-label subdomains under `kanadome.com`:

```text
app.kanadome.com
blog.kanadome.com
demo.kanadome.com
```

Private applications should use `internal.kanadome.com`:

```text
app.internal.kanadome.com
grafana.internal.kanadome.com
```

Template manifests are stored under:

```text
home-server/apps/networking/templates/
```

These files are examples only and are not included by Kustomize.

## Private Traefik Entry

Traefik is also exposed inside the tailnet:

```text
hostname: traefik-internal.taild5011b.ts.net
tailscale IP: 100.102.131.96
```

Cloudflare DNS has a DNS-only wildcard A record:

```text
name: *.internal
type: A
content: 100.102.131.96
proxy status: DNS only
```

Traefik requests the TLS certificate for
`home-lab.internal.kanadome.com` with ACME DNS-01 and the Cloudflare API token
stored in `secrets/traefik`.

Additional private Traefik hosts only need Kubernetes `IngressRoute` resources.
