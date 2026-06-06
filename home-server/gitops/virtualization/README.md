# Virtualization

This directory holds virtualization platform manifests for the plain Kubernetes
cluster.

Current status:

- VM workloads already use direct KubeVirt `DataVolume` and `VirtualMachine`
  manifests in `home-server/apps/vm`.
- The target control plane is self-managed KubeVirt/CDI.
- CDI scratch storage should use the Ceph-backed `ceph-block` StorageClass.
