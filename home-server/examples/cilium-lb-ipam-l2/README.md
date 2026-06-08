# Cilium LB IPAM And L2 Canary

These examples are for the medium-term VM LAN exposure path. They are not part
of the GitOps cluster kustomization yet. Use them only as a canary after the
short-term NodePort path is working.

Current cluster state:

- `kubeProxyReplacement: false`
- `routingMode: tunnel`
- no `CiliumLoadBalancerIPPool`
- no `CiliumL2AnnouncementPolicy`

Cilium L2 announcements require kube-proxy replacement and an L2 announcement
policy. Reserve an unused LAN IP or range before applying these examples.

## Prepare Cilium

Cilium L2 announcements require Cilium kube-proxy replacement. On Talos this
also means kube-proxy should be disabled in machine configuration with
`cluster.proxy.disabled: true`; do not leave kube-proxy and Cilium service
replacement intentionally competing over Service handling.

Update `home-server/gitops/network/cilium/helmrelease.yaml` in a separate,
reviewed networking change:

```yaml
k8sServiceHost: localhost
k8sServicePort: 7445
kubeProxyReplacement: true
l2announcements:
  enabled: true
k8sClientRateLimit:
  qps: 20
  burst: 40
```

The `localhost:7445` API endpoint uses Talos KubePrism, which is already
enabled in the current machine configuration. For the first live canary, follow
`home-server/docs/runbooks/cilium-lb-ipam-l2-migration.md`. It uses manual
merge patches in `home-server/gitops/network/cilium/`, briefly suspends the
parent Flux Kustomization, enables Cilium kube-proxy replacement, disables
kube-proxy in Talos, and only then applies the LoadBalancer canary resources.

Check the current state:

```bash
home-server/scripts/cilium-l2-vm-canary.sh check
```

Expected before the migration: `kube-proxy-replacement=false`,
`enable-l2-announcements=<unset>`, and `kube-proxy-daemonset=3/3`.

Expected after the migration: `kube-proxy-replacement=true`,
`enable-l2-announcements=true`, `enable-lb-ipam=true`, and
`kube-proxy-daemonset=absent`. `home-server/scripts/talos-kube-proxy-mode.sh`
should also show `CLUSTER_PROXY_DISABLED=true` for every node.

## Canary

Edit `cilium-lb-ip-pool.yaml` and replace the placeholder IP with a reserved
LAN address that is outside DHCP and not used by a node or device. Then set
`disabled: false`.

For an imperative canary that refuses to run until the Cilium prerequisites are
enabled:

```bash
export CILIUM_L2_CANARY_IP=192.168.11.240
home-server/scripts/cilium-l2-vm-smoke-test.sh
```

For manual debugging against an already running VM:

```bash
export CILIUM_L2_CANARY_IP=192.168.11.240
home-server/scripts/cilium-l2-vm-canary.sh apply
home-server/scripts/cilium-l2-vm-canary.sh ssh
```

The script targets `vm-workloads/debian-12-demo` by default. Override
`CILIUM_L2_CANARY_NAMESPACE`, `CILIUM_L2_CANARY_VM_NAME`,
`CILIUM_L2_CANARY_SSH_USER`, or `CILIUM_L2_CANARY_SSH_IDENTITY` when testing a
different VM.

Manual apply path:

```bash
kubectl apply -f home-server/examples/cilium-lb-ipam-l2/cilium-lb-ip-pool.yaml
kubectl apply -f home-server/examples/cilium-lb-ipam-l2/cilium-l2-policy.yaml
kubectl apply -f home-server/examples/cilium-lb-ipam-l2/debian-12-ssh-loadbalancer.yaml

kubectl -n vm-workloads get svc debian-12-demo-ssh-lb -o wide
kubectl get ciliumloadbalancerippool,ciliuml2announcementpolicy
ssh validator@<assigned-lan-ip>
```

Rollback:

```bash
home-server/scripts/cilium-l2-vm-canary.sh delete

kubectl delete -f home-server/examples/cilium-lb-ipam-l2/debian-12-ssh-loadbalancer.yaml --ignore-not-found
kubectl delete -f home-server/examples/cilium-lb-ipam-l2/cilium-l2-policy.yaml --ignore-not-found
kubectl delete -f home-server/examples/cilium-lb-ipam-l2/cilium-lb-ip-pool.yaml --ignore-not-found
```

Keep `externalTrafficPolicy: Cluster` for the first canary. Cilium L2
announcements can advertise from nodes that do not host a VM launcher Pod, so
`Local` can cause traffic drops during early testing.
