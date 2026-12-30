# Plain Talos Patches

These are non-secret Talos machine config patches for planned operational
changes. Generated machine configs, kubeconfigs, talosconfigs, and certificates
stay under `.local/` and must not be committed.

## Kubelet Serving Certificates

Apply `kubelet-serving-certificates.yaml` to every control-plane and worker
node. It enables Kubernetes-signed kubelet serving certificate rotation so
Metrics Server can verify kubelet TLS by node IP. After GitOps is available,
the HA `kubelet-serving-cert-approver` deployment validates and approves these
CSRs. During initial bootstrap, manually review and approve only
`kubernetes.io/kubelet-serving` CSRs whose node identity and SANs match the
expected Talos node; never approve unrelated pending CSRs in bulk.

## Cilium L2 VM Exposure

Use `cilium-no-kube-proxy.yaml` before enabling Cilium kube-proxy replacement,
LB IPAM, and L2 announcements.

The cluster runs without kube-proxy. `cilium-with-kube-proxy.yaml` brings it back; use
it only together with turning off `kubeProxyReplacement` in Cilium.

## Default CNI Removal

Talos installs flannel unless the control plane config says otherwise, and
recreates it if only the Kubernetes objects are deleted. Once Cilium is healthy,
apply `cilium-no-default-cni.yaml` to every control-plane node, then delete the
flannel objects:

```bash
talosctl -n 192.168.11.10,192.168.11.3,192.168.11.11 patch mc --mode=no-reboot \
  -p @talos/patches/cilium-no-default-cni.yaml
kubectl -n kube-system delete ds/kube-flannel cm/kube-flannel-cfg sa/flannel
kubectl delete clusterrolebinding/flannel clusterrole/flannel
```

The running control planes and their saved configs already have this patch. A rebuild of
the whole cluster needs flannel until Cilium takes over, because Flux needs Pod
networking to install Cilium: leave the patch out of the configs for that case.
Applying a config without the patch to a running control plane brings flannel back.

## Hyper-V Stoppable Worker

`talos-hyperv-a6.yaml` contains the non-secret machine-specific settings for
the optional Hyper-V worker at `192.168.11.12`. Combine it with the generated
worker base and `common.yaml` under `.local/plain-talos-rebuild/`; never commit
the rendered machine config because it contains Talos PKI.

Include `kubelet-serving-certificates.yaml` when generating the worker config.

The matching VM lifecycle script is
`scripts/ops/hyperv-talos-worker.ps1`. See
`docs/runbooks/hyperv-talos-worker.md` for provisioning, drain, stop,
start, and recovery procedures.
