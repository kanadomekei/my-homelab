# Security

## Secrets

- Store Kubernetes Secrets as SOPS-encrypted manifests.
- Keep Talos PKI, kubeconfigs, API tokens, and age private keys out of Git.
- Do not paste raw secrets into runbooks or PR descriptions.

## Exposure Policy

- Public apps use `*.kanadome.com`.
- Private apps use `*.internal.kanadome.com`.
- Private apps should be reachable only through Tailscale.
- Public routes should be reviewed before merge.

## Local Sensitive Files

```text
/home/kanadome/my-cozystack/.local/plain-talos-rebuild/
/home/kanadome/my-cozystack/kubeconfig
/home/kanadome/my-cozystack/talosconfig
/home/kanadome/.config/sops/age/keys.txt
```
