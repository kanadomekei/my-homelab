# Cloudflare Tunnel + Traefik

Public ingress is designed to use Cloudflare for external TLS termination and
Traefik for in-cluster HTTP routing.

## Dependency Boundary

Cloudflare is required for these paths:

```text
public app:        xxx.kanadome.com
public Knative:    <service>-<namespace>.kanadome.com
public status:     home-lab.kanadome.com
external TLS edge: Cloudflare HTTPS
```

Cloudflare is not the default transport for these paths:

```text
private app:       xxx.internal.kanadome.com -> Tailscale -> Traefik
Kairos image import:
  tenant-root DataVolume
    -> http://garage.garage.svc.cozy.local:3900/kairos-images/...
    -> Garage S3
```

`https://garage.kanadome.com` may remain available for human/off-cluster
inspection of Garage with credentials, but Kairos VM lifecycle should not depend
on Cloudflare Tunnel availability.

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
not require changing Cloudflare. Add a Traefik `IngressRoute` on the `web`
entryPoint with a `*.kanadome.com` host instead.

## Application Exposure Rules

Use these rules for new application endpoints:

| Application type | URL pattern | Kubernetes resource |
| --- | --- | --- |
| Public normal app | `xxx.kanadome.com` | Traefik `IngressRoute` on `web` |
| Private normal app | `xxx.internal.kanadome.com` | Traefik `IngressRoute` |
| Public Knative app | `<service>-<namespace>.kanadome.com` | Knative `Service` |

Do not add Cloudflare Tunnel routes for every public app. Cloudflare has a
wildcard route to Traefik, so the source of truth for new public apps is the
Kubernetes object in GitOps.

Private apps use the DNS-only Cloudflare wildcard
`*.internal.kanadome.com -> 100.102.131.96`, then enter Traefik through the
Tailscale LoadBalancer Service.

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

Monitoring checks:

```bash
kubectl get vmservicescrape,vmrule -n cloudflared
kubectl get vmservicescrape,vmrule -n traefik
kubectl get svc -n cloudflared cloudflared-metrics
kubectl get svc -n traefik traefik-metrics
```

External check:

```bash
curl -I https://home-lab.kanadome.com
```

Wildcard route check:

```bash
HOST="auto-check-$(date +%s).kanadome.com"
cat <<EOF | kubectl apply -f -
apiVersion: traefik.io/v1alpha1
kind: IngressRoute
metadata:
  name: public-auto-check
  namespace: tenant-root
spec:
  ingressClassName: traefik
  entryPoints:
    - web
  routes:
    - match: Host(\`${HOST}\`)
      kind: Rule
      services:
        - name: home-lab-status
          port: 80
EOF
curl -I "https://$HOST"
kubectl delete ingressroute -n tenant-root public-auto-check
```

Expected result:

```text
Before creating the IngressRoute: 404
After creating the IngressRoute: 200
After deleting the IngressRoute: 404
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

## Monitoring

GitOps installs metrics scraping and alert rules for the shared ingress path:

- `cloudflared/cloudflared-metrics` Service
- `cloudflared/cloudflared` VMServiceScrape
- `cloudflared/cloudflared-alerts` VMRule
- `traefik/traefik` VMServiceScrape
- `traefik/traefik-alerts` VMRule

Important alerts:

| Alert | Meaning |
| --- | --- |
| `CloudflaredUnavailable` | Public `*.kanadome.com` traffic cannot enter the cluster. |
| `CloudflaredReplicaBelowTarget` | Tunnel redundancy is reduced. |
| `TraefikUnavailable` | Public and private HTTP routing are affected. |
| `TraefikCertificateExpiringSoon` | Traefik is serving a certificate that expires within 14 days; check ACME DNS-01 and the Cloudflare API token. |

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
