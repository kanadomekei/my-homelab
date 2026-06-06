# Operations

Run commands from `/home/kanadome/my-cozystack` unless otherwise noted.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig
```

## Cluster Health

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy
kubectl -n rook-ceph get cephcluster rook-ceph
```

## Ceph Health

```bash
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
kubectl get storageclass
```

Expected:

- `HEALTH_OK`
- 3 OSDs up/in
- `ceph-block` is available

## GitOps

```bash
kubectl -n flux-system get kustomization,helmrelease
kubectl -n argocd get applications.argoproj.io
```

## Ingress

```bash
kubectl -n traefik get pods,svc
kubectl get ingressroute -A
kubectl get ingress -A
```
