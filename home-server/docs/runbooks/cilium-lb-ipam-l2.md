# Cilium LB IPAM And L2 VM LAN Exposure

Run from the repository root.

This runbook records the Cilium LB IPAM and L2 announcement baseline used for
VM LAN access. Use it for health checks, disposable canaries, and rollback.
Treat changes here as cluster networking changes, not VM-only changes.

## Target

```text
KubeVirt VM Service/type: LoadBalancer
  -> Cilium LB IPAM assigns a reserved LAN IP
  -> Cilium L2 announcements advertises that IP on 192.168.11.0/24
  -> SSH reaches the VM at <reserved-lan-ip>:22
```

## Canary Evidence

Last tested: 2026-06-08.

Result:

- the Cilium HelmRelease values enable kube-proxy replacement and L2
  announcements;
- Talos `cluster.proxy.disabled: true` was applied on all three nodes;
- kube-proxy DaemonSet was removed during the rollout;
- `home-server/scripts/smoke/cilium-l2-vm-smoke-test.sh` passed with
  `CILIUM_L2_CANARY_IP=192.168.11.240`;
- Cilium assigned `192.168.11.240` to the VM SSH LoadBalancer Service;
- L2 leader election created
  `cilium-l2announce-cilium-l2-vm-smoke-debian-12-l2-smoke-ssh-lb` on
  `talos-1bf2c`;
- SSH to `validator@192.168.11.240` succeeded;
- VM stop/start preserved root disk data and SSH through the same
  LoadBalancer IP continued to work;
- canary resources and namespace were cleaned up;
- `home-server/scripts/ops/status-check.sh daily` passed after the permanent
  rollout.

The canary proved the design works and the Cilium HelmRelease has been promoted
to the permanent GitOps baseline.

## Pre-Migration Baseline

```bash
home-server/scripts/smoke/cilium-l2-vm-canary.sh check
home-server/scripts/ops/talos-kube-proxy-mode.sh
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy
kubectl -n kube-system get cm cilium-config \
  -o jsonpath='{.data.kube-proxy-replacement}{"\n"}{.data.enable-l2-announcements}{"\n"}{.data.enable-lb-ipam}{"\n"}'
```

Expected before this migration:

- `kube-proxy-replacement=false`;
- `enable-l2-announcements=<unset>`;
- `enable-lb-ipam=true`;
- `CLUSTER_PROXY_DISABLED=false` on every Talos node;
- `kube-proxy` DaemonSet is ready.

## Current Baseline

Expected after promotion:

- `kube-proxy-replacement=true`;
- `enable-l2-announcements=true`;
- `enable-lb-ipam=true`;
- `CLUSTER_PROXY_DISABLED=true` on every Talos node;
- `kube-proxy` DaemonSet is absent.

The production VM LAN pool is tracked in `gitops/infrastructure/network/cilium-l2`:

- range: `192.168.11.240-192.168.11.249`;
- first persistent VM request: `ComputeInstance/vm-workloads/debian-12-lan`;
- first persistent VM SSH IP: auto-assigned from the pool.

Keep the full range excluded from the router DHCP scope. Use free addresses in
that range for future VM LoadBalancer Services.

Disposable canaries that create their own temporary Cilium IPPool must not use
an address inside this production pool. Use `192.168.11.239` only after
confirming it is outside DHCP and unused on the LAN.

## Preconditions

- Standard VM smoke test passes with NodePort:

  ```bash
  home-server/scripts/smoke/standard-vm-smoke-test.sh
  ```

- A single LAN IP is reserved outside DHCP and not assigned to any node or
  device. Use one IP for the first canary, not a range.
- `talosctl`, `kubectl`, `flux`, `cilium`, and SSH access are available from
  the Nix dev shell.
- The operator has console or Talos access to recover the cluster if Service
  routing breaks.

## Permanent Cilium Values

The permanent rollout uses these values in
`home-server/gitops/infrastructure/network/cilium/helmrelease.yaml`:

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

`localhost:7445` uses Talos KubePrism, which is enabled in the current Talos
machine configuration. Cilium L2 announcements also require kube-proxy
replacement.

For a temporary live canary before promotion, use the manual merge patch
instead of editing the GitOps source of truth:

```bash
flux -n flux-system suspend kustomization flux-system

kubectl -n kube-system patch helmrelease.helm.toolkit.fluxcd.io cilium \
  --type merge \
  --patch-file home-server/gitops/infrastructure/network/cilium/manual-l2-migration-merge-patch.yaml

flux -n kube-system reconcile helmrelease cilium --with-source
kubectl -n kube-system rollout status ds/cilium --timeout=10m
kubectl -n kube-system rollout status ds/cilium-envoy --timeout=10m
cilium status --wait
```

Suspending `flux-system` prevents the parent Kustomization from immediately
reverting the manual HelmRelease patch. Keep this window short and resume it in
the rollback or promotion step.

After Cilium is running with kube-proxy replacement, patch Talos machine
configuration so kube-proxy is disabled. The non-secret patch is tracked at
`home-server/bootstrap/plain-talos/patches/cilium-no-kube-proxy.yaml`.

Dry-run first:

```bash
talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 \
  patch machineconfig \
  --patch @home-server/bootstrap/plain-talos/patches/cilium-no-kube-proxy.yaml \
  --dry-run
```

Use `try` mode for the first live attempt so Talos rolls back if the operation
is not confirmed within the timeout:

```bash
talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 \
  patch machineconfig \
  --patch @home-server/bootstrap/plain-talos/patches/cilium-no-kube-proxy.yaml \
  --mode try \
  --timeout 5m

home-server/scripts/ops/talos-kube-proxy-mode.sh
```

If the cluster remains healthy during the try window, persist the same change:

```bash
talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 \
  patch machineconfig \
  --patch @home-server/bootstrap/plain-talos/patches/cilium-no-kube-proxy.yaml \
  --mode no-reboot

home-server/scripts/ops/talos-kube-proxy-mode.sh
```

After that change is active, remove any remaining kube-proxy DaemonSet if Talos
does not remove it automatically:

```bash
kubectl -n kube-system delete ds kube-proxy --ignore-not-found
```

## Verify The Migration

```bash
kubectl -n kube-system rollout status ds/cilium --timeout=10m
kubectl -n kube-system rollout status ds/cilium-envoy --timeout=10m
cilium status --wait
home-server/scripts/ops/talos-kube-proxy-mode.sh
home-server/scripts/ops/status-check.sh daily
home-server/scripts/smoke/cilium-l2-vm-canary.sh check
```

Expected after migration:

- `kube-proxy-replacement=true`;
- `enable-l2-announcements=true`;
- `enable-lb-ipam=true`;
- `CLUSTER_PROXY_DISABLED=true` on every Talos node;
- `kube-proxy-daemonset=absent`;
- Cilium and Cilium Envoy are ready on all nodes;
- regular ClusterIP and NodePort Services still work.

## Run The VM L2 Canary

Run the disposable end-to-end smoke test first. It creates a temporary VM,
assigns the reserved LAN IP through Cilium LB IPAM, verifies SSH through the
LoadBalancer IP, stops and starts the VM, verifies disk persistence, and then
cleans up.

```bash
export CILIUM_L2_CANARY_IP=192.168.11.239
home-server/scripts/smoke/cilium-l2-vm-smoke-test.sh
```

Use a reserved IP that is not already assigned to a persistent VM.

For manual debugging, start with a single demo VM and the same reserved LAN IP:

```bash
kubectl apply -f home-server/examples/standard-vm/debian-12-cloudinit.example.yaml
kubectl apply -f home-server/examples/standard-vm/debian-12.yaml
virtctl -n vm-workloads start debian-12-demo
kubectl -n vm-workloads wait vmi/debian-12-demo --for=condition=Ready --timeout=5m

export CILIUM_L2_CANARY_IP=192.168.11.239
home-server/scripts/smoke/cilium-l2-vm-canary.sh apply
home-server/scripts/smoke/cilium-l2-vm-canary.sh ssh
```

Confirm the assigned IP and L2 leader:

```bash
kubectl -n vm-workloads get svc debian-12-demo-ssh-lb -o wide
kubectl get ciliumloadbalancerippool,ciliuml2announcementpolicy
kubectl -n kube-system get lease | grep cilium-l2announce
```

## Rollback Canary Resources

```bash
home-server/scripts/smoke/cilium-l2-vm-canary.sh delete
```

## Rollback Cilium Migration

If Service networking breaks, restore the previous Cilium values:

```bash
kubectl -n kube-system patch helmrelease.helm.toolkit.fluxcd.io cilium \
  --type merge \
  --patch-file home-server/gitops/infrastructure/network/cilium/manual-kube-proxy-retained-merge-patch.yaml

talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 \
  patch machineconfig \
  --patch @home-server/bootstrap/plain-talos/patches/cilium-with-kube-proxy.yaml \
  --mode no-reboot

flux -n kube-system reconcile helmrelease cilium --with-source
kubectl -n kube-system rollout status ds/cilium --timeout=10m
kubectl -n kube-system rollout status ds/cilium-envoy --timeout=10m
home-server/scripts/ops/talos-kube-proxy-mode.sh
flux -n flux-system resume kustomization flux-system
```

Do not add more VM-specific LoadBalancer Services until each workload has a
reserved LAN IP and a clear owner.
