# Talos

The machine configs of all four nodes, without the secrets.

| File | Content |
| --- | --- |
| `versions.env` | Talos and Kubernetes versions |
| `cluster.yaml` | Settings of every node |
| `controlplane.yaml` | Settings of the three control planes, and how their disks are divided |
| `nodes/<name>.yaml` | Name, address and network port of one node |
| `render.sh` | Adds the secrets and writes complete configs outside Git |
| `pxe/` | Network installation |

## Change A Setting

```bash
nix develop -c talos/render.sh
node=talos-1bf2c ip=192.168.11.3
file=.local/plain-talos-rebuild/rendered/$node.yaml
nix develop -c talosctl -e $ip -n $ip apply-config --mode=no-reboot --dry-run --file $file
nix develop -c talosctl -e $ip -n $ip apply-config --mode=no-reboot --file $file
```

The dry run shows what would change. Read it every time: it must contain your change and
nothing else. Change one control plane at a time. When the API server restarts, wait until
its new Pod is ready before the next node.

To change versions, use [upgrade-nodes.md](../docs/runbooks/upgrade-nodes.md).

## Secrets

`render.sh` reads `.local/plain-talos-rebuild/secrets.yaml`, the output of `talosctl gen
secrets --from-controlplane-config` for this cluster. Whoever has this file controls the
cluster. Keep it out of Git and in the recovery copy.

## An Empty Cluster

Flux needs Pod networking to install Cilium, so a new cluster starts with flannel. Remove
`cluster.network.cni` from `controlplane.yaml` for the first render. Once Cilium is healthy,
put it back, render, apply it to each control plane, and delete flannel:

```bash
kubectl -n kube-system delete ds/kube-flannel cm/kube-flannel-cfg sa/flannel
kubectl delete clusterrolebinding/flannel clusterrole/flannel
```

The approver for kubelet certificates also comes from Flux. Until it runs, approve by hand
only `kubernetes.io/kubelet-serving` requests whose node name and address match a node.
