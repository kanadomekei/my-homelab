# Vault Manual Unseal

Vault uses Shamir manual unseal. After a node reboot, Talos upgrade, or Vault
Pod restart, the affected Vault Pod starts sealed and is not ready until three
unseal shares are provided.

Run from the repository root.

```bash
export KUBECONFIG=/home/kanadome/prod/homelab/my-homelab/.local/plain-talos-rebuild/kube/kubeconfig
```

## Sensitive Material Rules

- Keep `.local/vault-init.json` outside Git.
- Keep another copy of the unseal keys in a password manager or offline secret store.
- Store operator-created Raft snapshots under `.local/vault-snapshots/` with
  mode `0600`, then copy them to an encrypted off-machine location.
- Do not use the root token for day-to-day application access.
- Use the root token only for break-glass administration, policy changes, and
  writing bootstrap secrets that ESO must materialize.
- Do not paste unseal keys, root tokens, or Vault snapshot files into chat, PRs,
  issues, shell history, terminal transcripts, or unencrypted storage.

Validate the repository and local file handling:

```bash
scripts/ci/vault-material-status.py
```

CI runs the same check in `--ci` mode to make sure sensitive local Vault
material is ignored by Git and not tracked. The full local check also verifies
that `.local/vault-init.json` and Raft snapshots are present with restrictive
permissions.

## Initial Bootstrap

Use this only for a fresh Vault deployment or a destructive rebuild where Vault
has not been initialized. Initialization creates root and unseal material.

```bash
kubectl -n vault exec vault-0 -- vault operator init -format=json > .local/vault-init.json
chmod 0600 .local/vault-init.json
```

Unseal `vault-0`:

```bash
for i in 0 1 2; do
  key="$(jq -r ".unseal_keys_b64[$i]" .local/vault-init.json)"
  kubectl -n vault exec vault-0 -- vault operator unseal "$key" >/dev/null
done
```

Join and unseal the remaining Raft members:

```bash
kubectl -n vault exec vault-1 -- vault operator raft join http://vault-0.vault-internal:8200
kubectl -n vault exec vault-2 -- vault operator raft join http://vault-0.vault-internal:8200

for pod in vault-1 vault-2; do
  for i in 0 1 2; do
    key="$(jq -r ".unseal_keys_b64[$i]" .local/vault-init.json)"
    kubectl -n vault exec "$pod" -- vault operator unseal "$key" >/dev/null
  done
done
```

Enable audit logging, KV v2, and Kubernetes auth for External Secrets
Operator:

```bash
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault audit enable file file_path=/vault/audit/vault_audit.log

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault secrets enable -path=secret kv-v2

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault auth enable kubernetes

# Without a reviewer token and CA, Vault uses its own Pod's token, which Kubernetes
# renews. The in-cluster address does not depend on a single node.
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault write auth/kubernetes/config \
  kubernetes_host=https://kubernetes.default.svc:443

kubectl -n vault exec -i vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault policy write external-secrets - <<'POLICY'
path "secret/data/*" {
  capabilities = ["read"]
}

path "secret/metadata/*" {
  capabilities = ["read", "list"]
}
POLICY

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault write auth/kubernetes/role/external-secrets \
  bound_service_account_names=external-secrets \
  bound_service_account_namespaces=external-secrets \
  policies=external-secrets \
  ttl=24h

# For vault-backup.timer on the PC: it may only read a snapshot.
kubectl -n vault exec -i vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault policy write backup - <<'POLICY'
path "sys/storage/raft/snapshot" {
  capabilities = ["read"]
}
POLICY

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault write auth/kubernetes/role/backup \
  bound_service_account_names=vault-backup \
  bound_service_account_namespaces=vault \
  policies=backup \
  ttl=10m

unset VAULT_TOKEN
```

After bootstrap, copy `.local/vault-init.json` to a password manager or other
encrypted off-machine secret store. Do not rely on the repo-local copy alone.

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

## Raft Snapshot Backup

Use this monthly, before Vault upgrades, and before changing Vault storage
configuration. A Raft snapshot contains secret material. Treat the file as a
cluster-admin secret.

```bash
mkdir -p .local/vault-snapshots
chmod 0700 .local/vault-snapshots

SNAPSHOT=".local/vault-snapshots/vault-raft-$(date +%Y%m%d%H%M%S).snap"
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"

kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
  vault operator raft snapshot save /tmp/vault-raft.snap

kubectl -n vault cp vault-0:/tmp/vault-raft.snap "$SNAPSHOT"
kubectl -n vault exec vault-0 -- rm -f /tmp/vault-raft.snap
chmod 0600 "$SNAPSHOT"

ls -lh "$SNAPSHOT"
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault operator raft list-peers
unset VAULT_TOKEN
```

Record the snapshot path, size, and the Vault cluster state. Do not commit the
snapshot.

```bash
export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"
kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault operator raft list-peers
unset VAULT_TOKEN

for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
done
```

Copy the snapshot to encrypted off-machine storage. The local copy is only a
working recovery artifact.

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
2. Decide whether the recovery target is a Raft snapshot or Velero PVC restore.
3. Stop Vault writers first.
4. Suspend ESO-dependent rollouts if they would churn while Vault is down.
5. Restore Vault only from a backup that is consistent with the same Vault
   cluster generation and unseal key set.
6. Unseal every restored Vault Pod.
7. Verify ESO can read from the `vault` ClusterSecretStore.

Do not overwrite a healthy Vault cluster with an old backup unless the intended
outcome is a point-in-time rollback of every Vault-backed secret.

## Raft Snapshot Restore

This is destructive. Prefer testing in a lab cluster first. The snapshot must
come from the same Vault generation and must be unsealed with the same unseal
keys.

High-level order:

1. Announce a maintenance window.
2. Stop applications that depend on Vault-backed secrets if they cannot tolerate
   stale or missing values.
3. Suspend Vault HelmRelease reconciliation:

   ```bash
   flux -n vault suspend helmrelease vault
   ```

4. Scale Vault down and preserve the current PVCs until the restore succeeds:

   ```bash
   kubectl -n vault scale statefulset/vault --replicas=0
   kubectl -n vault get pvc
   ```

5. Bring up a single Vault Pod with the intended data volume, copy the snapshot
   into the Pod, and restore it:

   ```bash
   export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"
   kubectl -n vault cp <snapshot-file> vault-0:/tmp/vault-raft.snap
   kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" \
     vault operator raft snapshot restore -force /tmp/vault-raft.snap
   unset VAULT_TOKEN
   ```

6. Unseal `vault-0`, then bring back `vault-1` and `vault-2` one at a time.
7. Verify status and Raft peers:

   ```bash
   export VAULT_TOKEN="$(jq -r '.root_token' .local/vault-init.json)"
   kubectl -n vault exec vault-0 -- env VAULT_TOKEN="$VAULT_TOKEN" vault operator raft list-peers
   unset VAULT_TOKEN

   for pod in vault-0 vault-1 vault-2; do
     kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
   done
   kubectl get clustersecretstore vault
   kubectl -n external-secrets get pods
   ```

8. Resume Flux:

   ```bash
   flux -n vault resume helmrelease vault
   flux -n vault reconcile helmrelease vault --with-source
   ```

## Velero PVC Restore For Vault

Use Velero PVC restore only when the Raft snapshot path is not available. This
is also destructive and should be tested outside production first.

Requirements:

- pick an app-data backup that includes the `vault` namespace;
- stop Vault writers and announce a maintenance window;
- keep unseal keys and root token available outside the cluster;
- do not restore into production if the goal is only a drill.

For a tabletop drill, do not create a production Restore. Confirm only:

```bash
kubectl -n velero get backup --sort-by=.metadata.creationTimestamp | tail -20
kubectl -n velero describe backup <completed-app-data-backup>
kubectl -n vault get pvc
kubectl get clustersecretstore vault
```

For a real production restore, suspend the Vault HelmRelease, scale Vault down,
restore `vault` with `restorePVs: true`, then unseal all Pods before resuming
ESO-dependent workloads.
