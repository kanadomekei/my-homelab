# Security

## Secrets

- Keep Talos PKI, kubeconfigs, and API tokens out of Git.
- Do not paste raw secrets into runbooks or PR descriptions.
- Manage long-lived application and integration secrets in Vault.
- Keep Vault root tokens, unseal keys, and recovery keys out of Git and chat logs.
- Use External Secrets Operator to materialize Kubernetes Secrets from Vault when an app still expects native Kubernetes Secret objects.

## Vault

Vault is deployed by Flux into the `vault` namespace with integrated Raft storage on `ceph-block`.
The Vault UI service is ClusterIP-only by default.
Do not expose it publicly unless Cloudflare Access and Vault policies are configured first.

Vault intentionally uses manual unseal.
Do not add a Vault `seal` stanza for cloud KMS or Transit auto-unseal unless this operating decision is changed.

For routine unseal after node or Pod restarts, use
`runbooks/vault-manual-unseal.md`.

Root token use is break-glass only. Prefer scoped Vault policies for routine
work. If the root token is used to update an ESO-backed secret, unset it from
the shell immediately after use.

Raft snapshots are sensitive because they contain secret data. Store local
snapshots only under the ignored `.local/vault-snapshots/` directory with file
mode `0600`, then copy them to encrypted off-machine storage. Do not rely on
Velero alone for Vault recovery; keep both unseal material and a recent Raft
snapshot available outside the cluster.

Initial setup is manual because it creates root and unseal material.
Store the generated init material somewhere outside Git, preferably under the repo-local ignored `.local/` directory and a separate password manager.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig

kubectl -n vault exec vault-0 -- vault operator init -format=json > .local/vault-init.json
chmod 0600 .local/vault-init.json

kubectl -n vault exec vault-0 -- vault operator unseal "$(jq -r '.unseal_keys_b64[0]' .local/vault-init.json)"
kubectl -n vault exec vault-0 -- vault operator unseal "$(jq -r '.unseal_keys_b64[1]' .local/vault-init.json)"
kubectl -n vault exec vault-0 -- vault operator unseal "$(jq -r '.unseal_keys_b64[2]' .local/vault-init.json)"
```

After `vault-0` is unsealed, join and unseal the other Raft members:

```bash
kubectl -n vault exec vault-1 -- vault operator raft join http://vault-0.vault-internal:8200
kubectl -n vault exec vault-1 -- vault operator unseal "$(jq -r '.unseal_keys_b64[0]' .local/vault-init.json)"
kubectl -n vault exec vault-1 -- vault operator unseal "$(jq -r '.unseal_keys_b64[1]' .local/vault-init.json)"
kubectl -n vault exec vault-1 -- vault operator unseal "$(jq -r '.unseal_keys_b64[2]' .local/vault-init.json)"

kubectl -n vault exec vault-2 -- vault operator raft join http://vault-0.vault-internal:8200
kubectl -n vault exec vault-2 -- vault operator unseal "$(jq -r '.unseal_keys_b64[0]' .local/vault-init.json)"
kubectl -n vault exec vault-2 -- vault operator unseal "$(jq -r '.unseal_keys_b64[1]' .local/vault-init.json)"
kubectl -n vault exec vault-2 -- vault operator unseal "$(jq -r '.unseal_keys_b64[2]' .local/vault-init.json)"
```

Enable audit logging after login:

```bash
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"
kubectl -n vault exec vault-0 -- vault audit enable file file_path=/vault/audit/vault_audit.log
```

Enable a KV v2 mount and Kubernetes auth for External Secrets Operator:

```bash
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault secrets enable -path=secret kv-v2
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault auth enable kubernetes

KUBE_HOST="$(kubectl config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.server}')"
KUBE_CA_CERT="$(kubectl config view --raw --minify --flatten -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d)"
TOKEN_REVIEWER_JWT="$(kubectl -n vault create token vault --duration=8760h)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault write auth/kubernetes/config \
  token_reviewer_jwt="$TOKEN_REVIEWER_JWT" \
  kubernetes_host="$KUBE_HOST" \
  kubernetes_ca_cert="$KUBE_CA_CERT"

kubectl -n vault exec -i vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault policy write external-secrets - <<'POLICY'
path "secret/data/*" {
  capabilities = ["read"]
}

path "secret/metadata/*" {
  capabilities = ["read", "list"]
}
POLICY

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault write auth/kubernetes/role/external-secrets \
  bound_service_account_names=external-secrets \
  bound_service_account_namespaces=external-secrets \
  policies=external-secrets \
  ttl=24h
```

## External Secrets

External Secrets Operator reads from the `vault` `ClusterSecretStore`.
Application manifests should reference ordinary Kubernetes Secrets, while `ExternalSecret` resources define how those Secrets are materialized from Vault.

Current Vault-backed Secrets:

- `velero/velero-cloud-credentials` from `secret/data/velero/cloudflare-r2`
- `pl/pixie-deploy-key` from `secret/data/pixie/deploy-key`
- `cloudflare-tunnel/home-lab-tunnel-token` from `secret/data/cloudflare/home-lab-tunnel`
- `kite-system/kite-config` from `secret/data/kite/config`
- `kite-system/kite-runtime` from `secret/data/kite/runtime`
- `monitoring/grafana-admin-credentials` from `secret/data/grafana/admin`

Secrets intentionally not backed by Vault:

- Helm release state Secrets such as `sh.helm.release.v1.*`
- Operator-generated Rook/Ceph Secrets
- Cilium and Hubble generated CA/TLS Secrets
- Pixie/Vizier generated cluster, deploy, and TLS Secrets
- External Secrets webhook TLS Secret
- Flux bootstrap Secret
- Kubernetes bootstrap token Secrets

Do not move controller-generated Secrets into Vault unless the owning controller supports that lifecycle.
Do not move the Flux bootstrap Secret into Vault while Flux is responsible for installing Vault and External Secrets Operator, because that creates a bootstrap dependency loop.

## Local Sensitive Files

```text
/home/kanadome/my-cozystack/.local/plain-talos-rebuild/
/home/kanadome/my-cozystack/.local/vault-init.json
/home/kanadome/my-cozystack/.local/vault-snapshots/
/home/kanadome/my-cozystack/kubeconfig
/home/kanadome/my-cozystack/talosconfig
```
