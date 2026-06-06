# Status Check

```bash
cd /home/kanadome/my-cozystack
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=.local/plain-talos-rebuild/talosconfig
```

## Kubernetes

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy
flux -n flux-system get kustomizations
```

Expected:

- all nodes are `Ready`;
- Cilium, Cilium Envoy, and kube-proxy are `3/3`.
- Flux Kustomizations are `Ready=True`.

## Rook/Ceph

```bash
kubectl -n rook-ceph get cephcluster rook-ceph
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
```

Expected:

- `HEALTH_OK`;
- 3 monitors in quorum;
- 3 OSDs up/in;
- PGs are `active+clean`.

## Vault

```bash
kubectl -n vault get pods
for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
done
```

Expected:

- all Vault Pods are `1/1 Running`;
- `sealed` is `false` for every Pod.

## Virtualization

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n cdi get cdi cdi
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- KubeVirt is `Deployed`;
- CDI is available;
- every node has `KATA=3.26.0`;
- KubeVirt device plugins expose `kvm`, `tun`, and `vhost-net`.

## Public Endpoints

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for every URL.
