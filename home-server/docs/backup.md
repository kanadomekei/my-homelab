# Backup

Velero is the cluster backup tool. Cloudflare R2 is used as the S3-compatible
off-cluster object store.

## Current Design

- Namespace: `velero`
- Helm chart: `vmware-tanzu/velero`
- Velero: `v1.18.1`
- AWS plugin: `velero/velero-plugin-for-aws:v1.14.0`
- R2 bucket: `home-lab-backup`
- R2 prefix: `velero/plain-talos`
- R2 endpoint: `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com`
- Credentials source: Vault path `secret/data/velero/cloudflare-r2`
- Kubernetes Secret materialized by ESO: `velero/velero-cloud-credentials`

The HelmRelease is intentionally staged with `spec.suspend: true` until the R2
S3 API credentials exist in Vault.

## Store R2 Credentials

Create a Cloudflare R2 API token with Object Read & Write permission scoped to
the `home-lab-backup` bucket. Store the resulting Access Key ID and Secret
Access Key in Vault:

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export VAULT_TOKEN="$(jq -r '.root_token' /home/kanadome/my-cozystack/.local/vault-init.json)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault kv put \
  secret/velero/cloudflare-r2 \
  access_key_id="<R2_ACCESS_KEY_ID>" \
  secret_access_key="<R2_SECRET_ACCESS_KEY>"
```

## Enable Velero

After ESO creates `velero/velero-cloud-credentials`, unsuspend the HelmRelease:

```bash
flux -n velero resume helmrelease velero
flux -n velero reconcile helmrelease velero --with-source
```

Check status:

```bash
kubectl -n velero get pods
kubectl -n velero get backupstoragelocation
kubectl -n velero get schedules
```

## Backup Schedules

Two schedules are declared:

- `cluster-resources-daily`: resource backup only, no volume data.
- `app-data-daily`: filesystem backup for selected application namespaces.

CSI volume snapshots are not enabled yet because the cluster does not currently
have the Kubernetes VolumeSnapshot CRDs and classes installed.
