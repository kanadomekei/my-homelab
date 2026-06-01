# Operations

Run commands from `/home/kanadome/my-cozystack` unless otherwise noted.

## Environment

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/talosconfig
```

## Health Checks

```bash
kubectl get nodes -o wide
kubectl get hr -A
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded -o wide
kubectl get storageclass
kubectl get ingress -A -o wide
```

## LINSTOR Checks

```bash
kubectl exec -n cozy-linstor deploy/linstor-controller -- linstor node list
kubectl exec -n cozy-linstor deploy/linstor-controller -- linstor storage-pool list
```

Expected storage pool:

- Pool name: `data`
- Driver: `ZFS`
- Nodes: `talos-70c40`, `talos-1bf2c`, `talos-e39bb`

## Dashboard

Open:

```text
https://dashboard.192.168.11.240.sslip.io/
```

To retrieve the root tenant API token:

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d
```

Do not commit the token.

