# Traefik Secrets

Store only SOPS-encrypted Traefik runtime Secrets here.

Expected Secret:

```text
namespace: traefik
name: traefik-cloudflare-api-token
key: CF_DNS_API_TOKEN
```

This token is used by Traefik ACME DNS-01 with Cloudflare.

