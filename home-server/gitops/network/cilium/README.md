# Cilium

Flux applies `helmrepository.yaml` and `helmrelease.yaml` through the plain
Talos cluster kustomization.

The tracked HelmRelease is the permanent VM LAN exposure baseline:

- Cilium kube-proxy replacement is enabled.
- Cilium L2 announcements are enabled.
- LB IPAM is enabled by the Cilium chart.
- Cilium talks to the Kubernetes API through Talos KubePrism at
  `localhost:7445`.

The `manual-*-merge-patch.yaml` files are not listed in `kustomization.yaml`.
They are operational patches for migration or rollback and must only be
applied through `docs/runbooks/cilium-lb-ipam-l2-migration.md`.
