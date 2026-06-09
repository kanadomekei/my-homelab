# Cilium LB IPAM And L2 Canary Examples

These examples are for disposable VM LAN exposure tests. They are not part of
the GitOps cluster kustomization.

The permanent VM LAN pool is managed in:

```text
home-server/gitops/infrastructure/network/cilium-l2
```

That production pool owns `192.168.11.240-192.168.11.249`. Do not create
another `CiliumLoadBalancerIPPool` that overlaps it. The example pool uses
`192.168.11.239` as a one-IP canary range, and that address must also be
reserved outside DHCP before use.

## Current Prerequisites

The cluster is expected to already have:

- Cilium kube-proxy replacement enabled;
- Cilium L2 announcements enabled;
- Cilium LB IPAM enabled;
- Talos `cluster.proxy.disabled: true` on every node;
- no `kube-proxy` DaemonSet.

Check that with:

```bash
home-server/scripts/smoke/cilium-l2-vm-canary.sh check
home-server/scripts/ops/talos-kube-proxy-mode.sh
```

## Preferred Disposable Test

Use the scripted smoke test. It creates a temporary VM, assigns the canary IP,
verifies SSH over L2, checks restart persistence, and cleans up.

```bash
export CILIUM_L2_CANARY_IP=192.168.11.239
home-server/scripts/smoke/cilium-l2-vm-smoke-test.sh
```

## Manual Debug Path

For manual debugging against `vm-workloads/debian-12-demo`:

```bash
export CILIUM_L2_CANARY_IP=192.168.11.239
home-server/scripts/smoke/cilium-l2-vm-canary.sh apply
home-server/scripts/smoke/cilium-l2-vm-canary.sh ssh
home-server/scripts/smoke/cilium-l2-vm-canary.sh delete
```

Override `CILIUM_L2_CANARY_NAMESPACE`, `CILIUM_L2_CANARY_VM_NAME`,
`CILIUM_L2_CANARY_SSH_USER`, or `CILIUM_L2_CANARY_SSH_IDENTITY` when testing a
different VM.

Manual resource apply path:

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
home-server/scripts/smoke/cilium-l2-vm-canary.sh delete

kubectl delete -f home-server/examples/cilium-lb-ipam-l2/debian-12-ssh-loadbalancer.yaml --ignore-not-found
kubectl delete -f home-server/examples/cilium-lb-ipam-l2/cilium-l2-policy.yaml --ignore-not-found
kubectl delete -f home-server/examples/cilium-lb-ipam-l2/cilium-lb-ip-pool.yaml --ignore-not-found
```

Keep `externalTrafficPolicy: Cluster` for canaries. Cilium L2 announcements can
advertise from nodes that do not host a VM launcher Pod, so `Local` can cause
traffic drops during early testing.
