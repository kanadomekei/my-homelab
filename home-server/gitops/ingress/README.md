# Ingress

This directory contains externally-facing ingress components managed by Flux.

Scope:

- `traefik/`: Public HTTP routing target for Cloudflare Tunnel.
- `cloudflared/`: Cloudflare Tunnel connector for `kanadome.com` public ingress.

TLS for public hostnames is terminated by Cloudflare. Traefik initially receives
plain HTTP from `cloudflared` inside the cluster.
