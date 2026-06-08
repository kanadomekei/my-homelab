# Plain Talos Patches

These are non-secret Talos machine config patches for planned operational
changes. Generated machine configs, kubeconfigs, talosconfigs, and certificates
stay under `.local/` and must not be committed.

## Cilium L2 VM Exposure

Use `cilium-no-kube-proxy.yaml` before enabling Cilium kube-proxy replacement,
LB IPAM, and L2 announcements.

Use `cilium-with-kube-proxy.yaml` when rolling back to the current baseline
where Cilium runs with kube-proxy retained.
