# Vault Manual Unseal

Vault uses Shamir manual unseal. After a node reboot, Talos upgrade, or Vault
Pod restart, the affected Vault Pod starts sealed and is not ready until three
unseal shares are provided.

Run from the repository root.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
```

## Sensitive Material Rules

- Keep `.local/vault-init.json` outside Git.
- Keep another copy of the unseal keys in a password manager or offline secret store.
- Do not use the root token for day-to-day application access.
- Use the root token only for break-glass administration, policy changes, and
  writing bootstrap secrets that ESO must materialize.
- Do not paste unseal keys or root tokens into chat, PRs, issues, shell history,
  or terminal transcripts.

## Check Status

```bash
kubectl -n vault get pods -o wide

for pod in vault-0 vault-1 vault-2; do
  echo "== $pod =="
  kubectl -n vault exec "$pod" -- vault status || true
done
```

## Unseal One Pod

Replace `vault-0` with the sealed Pod name.

```bash
for i in 0 1 2; do
  key="$(jq -r ".unseal_keys_b64[$i]" .local/vault-init.json)"
  kubectl -n vault exec vault-0 -- vault operator unseal "$key" >/dev/null
done

kubectl -n vault exec vault-0 -- vault status
kubectl -n vault wait pod/vault-0 --for=condition=Ready --timeout=2m
```

Do not print the unseal keys or root token in terminal scrollback, logs, commit
messages, PR descriptions, or chat.

## Unseal All Pods

Use this after a rolling Talos upgrade or full cluster reboot.

```bash
for pod in vault-0 vault-1 vault-2; do
  sealed="$(kubectl -n vault exec "$pod" -- vault status -format=json | jq -r '.sealed')"
  if [ "$sealed" = "true" ]; then
    for i in 0 1 2; do
      key="$(jq -r ".unseal_keys_b64[$i]" .local/vault-init.json)"
      kubectl -n vault exec "$pod" -- vault operator unseal "$key" >/dev/null
    done
  fi
done

kubectl -n vault get pods
for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
done
```

## Update A Vault-Backed Secret

Use this for secrets such as Velero R2 credentials. Replace only the specific
path and keys needed.

```bash
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault kv put \
  secret/velero/cloudflare-r2 \
  access_key_id="<R2_ACCESS_KEY_ID>" \
  secret_access_key="<R2_SECRET_ACCESS_KEY>"

kubectl -n velero annotate externalsecret velero-cloud-credentials \
  force-sync="$(date +%s)" \
  --overwrite

kubectl -n velero wait externalsecret/velero-cloud-credentials \
  --for=condition=Ready \
  --timeout=2m
```

Unset the token after use:

```bash
unset VAULT_TOKEN
```

## Restart And Unseal Drill

Use this after changing Vault chart values or during a planned maintenance
window. Do not run it while another node is unhealthy.

```bash
kubectl -n vault rollout restart statefulset/vault
kubectl -n vault rollout status statefulset/vault --timeout=10m || true

for pod in vault-0 vault-1 vault-2; do
  sealed="$(kubectl -n vault exec "$pod" -- vault status -format=json | jq -r '.sealed')"
  if [ "$sealed" = "true" ]; then
    for i in 0 1 2; do
      key="$(jq -r ".unseal_keys_b64[$i]" .local/vault-init.json)"
      kubectl -n vault exec "$pod" -- vault operator unseal "$key" >/dev/null
    done
  fi
done

for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
done
```

## Vault Restore Notes

Vault stores its Raft data on `ceph-block` PVCs. Treat Vault restore as a
cluster maintenance task:

1. Prefer fixing or unsealing the existing Raft cluster before restoring data.
2. If a restore is required, stop Vault writers first.
3. Restore Vault PVCs only from a backup that is consistent with the same Vault
   cluster generation.
4. Unseal every restored Vault Pod.
5. Verify ESO can read from the `vault` ClusterSecretStore.

Do not overwrite a healthy Vault cluster with an old backup unless the intended
outcome is a point-in-time rollback of every Vault-backed secret.
