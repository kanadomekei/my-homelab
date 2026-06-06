# Secrets

Secrets are stored as SOPS-encrypted Kubernetes Secret manifests.

## Encrypt

```bash
sops --encrypt --in-place path/to/secret.enc.yaml
```

## Decrypt For Inspection

```bash
sops --decrypt path/to/secret.enc.yaml
```

Do not commit plaintext secrets.
