# Networking Templates

These files are examples for adding public and private applications through
Traefik.

They are intentionally not referenced from `../kustomization.yaml`, so they do
not create Kubernetes resources by themselves.

## Public Application

Use `public-app-ingress.yaml` for services that should be reachable from the
internet through Cloudflare Tunnel:

```text
xxx.kanadome.com
```

Cloudflare already has a wildcard Tunnel route:

```text
*.kanadome.com -> http://traefik.traefik.svc.cozy.local
```

After creating the Ingress, no Cloudflare change is normally required.

## Private Application

Use `private-app-ingressroute.yaml` for services that should be reachable only
from tailnet-connected devices:

```text
xxx.internal.kanadome.com
```

Cloudflare DNS already has a DNS-only wildcard record:

```text
*.internal.kanadome.com -> 100.102.131.96
```

Traefik uses the `cloudflare` ACME resolver to issue Let's Encrypt certificates
with DNS-01.

## Knative Application

Use `knative-service.yaml` for Knative applications. Knative services are routed
through Cloudflare Tunnel and Traefik automatically.

```text
<service>-<namespace>.kanadome.com
```

For example:

```text
example-knative-app-tenant-root.kanadome.com
```

Kourier is internal-only; public traffic reaches Knative through:

```text
Cloudflare Tunnel -> Traefik -> kourier-internal -> Knative Service
```
