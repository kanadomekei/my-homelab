# Vault Manual Unseal

Vault uses Shamir manual unseal. After a node reboot, Talos upgrade, or Vault
Pod restart, the affected Vault Pod starts sealed and is not ready until three
unseal shares are provided.

Run from the repository root.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
```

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
