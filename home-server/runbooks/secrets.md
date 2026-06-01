# Secrets

Secrets are managed with SOPS and age.

Local private key:

```text
/home/kanadome/.config/sops/age/keys.txt
```

Flux decryption Secret:

```text
namespace: home-gitops
name: sops-age
key: age.agekey
```

Encrypt a Secret:

```bash
SOPS_AGE_KEY_FILE=/home/kanadome/.config/sops/age/keys.txt \
  sops --encrypt --in-place home-server/secrets/tenant-root/example.enc.yaml
```

Decrypt locally for inspection:

```bash
SOPS_AGE_KEY_FILE=/home/kanadome/.config/sops/age/keys.txt \
  sops --decrypt home-server/secrets/tenant-root/example.enc.yaml
```

Rules:

- Commit only `*.enc.yaml` files.
- Never commit age private keys.
- Back up `/home/kanadome/.config/sops/age/keys.txt` offline.
- Prefer Flux for Secrets and Argo CD for app resources that reference those Secrets.
