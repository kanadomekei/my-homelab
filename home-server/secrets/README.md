# Secrets

Only SOPS-encrypted Kubernetes Secrets should be committed here.

- `tenant-root/`: Tenant-level encrypted secrets.
- `velero/`: Velero Cloudflare R2 encrypted credentials.
- `kite/`: Kite dashboard encrypted runtime secret.
- `cloudflared/`: Cloudflare Tunnel token for public ingress.
- `traefik/`: Cloudflare DNS API token for Traefik ACME DNS-01.
- `garage/`: Garage S3 credentials for Kairos image artifacts.
- `actions-runner/`: GitHub Actions Runner Controller authentication.

Rules:

- Commit `*.enc.yaml` files only.
- Do not commit age private keys, kubeconfigs, API tokens, or OAuth secrets.
- See `../runbooks/secrets.md` for encrypt/decrypt commands.
