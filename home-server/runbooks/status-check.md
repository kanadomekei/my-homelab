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
```

Expected:

- all nodes are `Ready`;
- Cilium, Cilium Envoy, and kube-proxy are `3/3`.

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
