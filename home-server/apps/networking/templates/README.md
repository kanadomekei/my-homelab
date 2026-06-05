# Networking Templates

These files are examples for adding public and private applications through
Traefik.

They are intentionally not referenced from `../kustomization.yaml`, so they do
not create Kubernetes resources by themselves.

## Public Application

Use `public-app-ingress.yaml` for services that should be reachable from the
internet through Cloudflare Tunnel and Traefik:

```text
xxx.kanadome.com
```

Cloudflare already has a wildcard Tunnel route:

```text
*.kanadome.com -> http://traefik.traefik.svc.cozy.local
```

After creating the `IngressRoute`, no Cloudflare change is normally required.

Use Traefik `IngressRoute` on the `web` entryPoint for normal public apps. Use
Knative `Service` for Knative apps. Do not create per-app Cloudflare Tunnel
routes unless the wildcard route is intentionally being bypassed.

Copy the template to the app directory and rename it to show intent:

```text
<app>-public-ingressroute.yaml
```

New normal applications should use the `apps` namespace unless there is a
specific reason to keep them in a platform namespace.

Review checklist:

- the hostname ends with `.kanadome.com`;
- the hostname is not under `.internal.kanadome.com`;
- the app is intentionally public;
- the backend Service name and port match the app;
- the app has its own authentication if it needs user-level access control.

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

Use Traefik `IngressRoute` for private apps because it lets each route opt into
the `websecure` entrypoint and the Cloudflare ACME resolver explicitly.

Copy the template to the app directory and rename it to show intent:

```text
<app>-private-ingressroute.yaml
```

New private app routes should also use the `apps` namespace. Keep `tenant-root`
only for existing Cozystack-owned resources that have not been migrated yet.

Review checklist:

- the hostname ends with `.internal.kanadome.com`;
- the Cloudflare DNS record is DNS-only, not proxied;
- the backend Service name and port match the app;
- the app is safe to expose to tailnet members;
- the route uses `websecure` and `tls.certResolver: cloudflare`.

## Knative Application

Use `knative-service.yaml` for Knative applications. Knative services are routed
through Cloudflare Tunnel and Traefik automatically.

```text
<service>-<namespace>.kanadome.com
```

For example:

```text
example-knative-app-apps.kanadome.com
```

Kourier is internal-only; public traffic reaches Knative through:

```text
Cloudflare Tunnel -> Traefik -> kourier-internal -> Knative Service
```

Recommended starting autoscaling values:

```yaml
containerConcurrency: 10
metadata:
  annotations:
    autoscaling.knative.dev/target: "10"
    autoscaling.knative.dev/min-scale: "0"
    autoscaling.knative.dev/max-scale: "5"
```

Review checklist:

- the generated public hostname is acceptable:
  `<service>-<namespace>.kanadome.com`;
- the container listens on the configured port;
- `containerConcurrency`, `target`, `min-scale`, and `max-scale` match the
  workload behavior;
- long-running stateful workloads should not be deployed as Knative Services.
