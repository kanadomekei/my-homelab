# Status Check Runbook

```bash
cd /home/kanadome/my-cozystack
export KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/talosconfig
```

## Kubernetes

```bash
kubectl get nodes -o wide
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded -o wide
kubectl get hr -A --no-headers | awk '$4!="True"{print}'
```

Expected:

- All three nodes are `Ready`.
- No non-running pods, except short-lived install jobs.
- No non-ready HelmReleases after upgrades settle.

## Storage

```bash
kubectl get storageclass
kubectl exec -n cozy-linstor deploy/linstor-controller -- linstor storage-pool list
```

Expected:

- `replicated` is default.
- `local` exists.
- `data` pool is `Ok` on all three nodes.

## Dashboard

```bash
curl -kI https://dashboard.192.168.11.240.sslip.io/
```

Expected:

- `HTTP/2 302`
- `location: /oauth2/sign_in`

