# Virtualization

This directory holds future virtualization platform manifests.

Nothing in this directory is referenced from the current root
`home-server/kustomization.yaml`. That is intentional: the current cluster still
receives KubeVirt and CDI from Cozystack Packages.

Use this area for the plain Kubernetes migration path only.

Current status:

- VM workloads already use direct KubeVirt `DataVolume` and `VirtualMachine`
  manifests in `home-server/apps/vm`.
- The KubeVirt/CDI control plane is still Cozystack-managed.
- The target control plane is self-managed KubeVirt/CDI with CDI scratch storage
  on a Ceph-backed StorageClass.

