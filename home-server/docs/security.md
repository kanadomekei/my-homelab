# Security

## Secrets

- Keep Talos PKI, kubeconfigs, and API tokens out of Git.
- Do not paste raw secrets into runbooks or PR descriptions.

## Local Sensitive Files

```text
/home/kanadome/my-cozystack/.local/plain-talos-rebuild/
/home/kanadome/my-cozystack/kubeconfig
/home/kanadome/my-cozystack/talosconfig
```
