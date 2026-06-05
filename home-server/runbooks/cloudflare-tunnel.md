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

Decision rules:

- Use public ingress only when the service is intended for unauthenticated
  internet reachability, external users, webhooks, or public demos.
- Use private ingress for admin tools, dashboards, internal APIs, databases,
  development apps, and anything that assumes tailnet membership.
- Use Knative when the app should scale to zero, scale by request concurrency,
  or be treated as a serverless workload.
- Do not expose databases directly through Cloudflare Tunnel or Traefik HTTP.
  Use private network access, Tailscale, or application-level gateways instead.
- Do not use `*.internal.kanadome.com` for anything that must work without
  Tailscale.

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

Normal public app flow:

1. Copy `home-server/apps/networking/templates/public-app-ingress.yaml`.
2. Rename the copy to match the app, for example
   `home-server/apps/networking/my-app-public-ingressroute.yaml`.
3. Set `metadata.name`, `routes.match`, service name, and service port.
4. Use `metadata.namespace: apps` for new normal apps unless the backend Service
   intentionally lives in a different dedicated namespace.
5. Add the new file to the target `kustomization.yaml`.
6. Open a pull request and confirm the host is intentionally public.
7. After merge and sync, check:

```bash
curl -I https://my-app.kanadome.com
kubectl get ingressroute -A | rg 'my-app|kanadome.com'
```

Normal private app flow:

1. Copy `home-server/apps/networking/templates/private-app-ingressroute.yaml`.
2. Rename the copy to match the app, for example
   `home-server/apps/networking/my-app-private-ingressroute.yaml`.
3. Set `metadata.name`, `routes.match`, service name, and service port.
4. Use `metadata.namespace: apps` for new normal apps unless the backend Service
   intentionally lives in a different dedicated namespace.
5. Add the new file to the target `kustomization.yaml`.
6. Open a pull request and confirm the host ends in `.internal.kanadome.com`.
7. After merge and sync, check from a Tailscale-connected device:

```bash
curl -I https://my-app.internal.kanadome.com
kubectl get ingressroute -A | rg 'my-app|internal.kanadome.com'
```

Knative app flow:

1. Copy `home-server/apps/networking/templates/knative-service.yaml` into the
   app namespace or app GitOps directory.
2. Set `metadata.name`, image, port, and autoscaling annotations.
3. Use `metadata.namespace: apps` for simple new Knative apps, or a dedicated
   app namespace when isolation is needed.
4. Open a pull request and confirm the expected public URL:

```text
https://<service>-<namespace>.kanadome.com
```

5. After merge and sync, check:

```bash
curl -I https://<service>-<namespace>.kanadome.com
kubectl get ksvc -A
```

## Deleting Applications

Delete ingress from Git first. Do not delete the Cloudflare wildcard Tunnel
route for a single app.

Normal public app deletion:

1. Remove the app-specific `IngressRoute` file from Git.
2. Remove it from the relevant `kustomization.yaml`.
3. Merge the pull request and wait for GitOps sync.
4. Confirm the hostname no longer routes:

```bash
curl -I https://my-app.kanadome.com
kubectl get ingressroute -A | rg 'my-app|my-app.kanadome.com' || true
```

Normal private app deletion:

1. Remove the app-specific private `IngressRoute` file from Git.
2. Remove it from the relevant `kustomization.yaml`.
3. Merge the pull request and wait for GitOps sync.
4. Confirm the hostname no longer routes from a Tailscale-connected device:

```bash
curl -I https://my-app.internal.kanadome.com
kubectl get ingressroute -A | rg 'my-app|my-app.internal.kanadome.com' || true
```

Knative app deletion:

1. Remove the Knative `Service` manifest from Git.
2. Remove it from the relevant `kustomization.yaml`.
3. Merge the pull request and wait for GitOps sync.
4. Confirm `ksvc`, `Revision`, and Pods are gone:

```bash
kubectl get ksvc,revision,pod -n <namespace> | rg '<service>' || true
```

If a resource remains after Git removal, check whether the owning Argo CD
Application has pruning enabled before deleting it manually.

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
