# Rook/Ceph

Three OSDs, one on each physical node, on the partition labeled `r-osd-data`.
`ceph-block` is the default and only StorageClass. CephFS and object storage are off
until something needs them.

- `useAllDevices` is `false`, so Ceph never takes a disk by itself.
- Do not put `ceph` in a GPT partition label: `ceph-volume` rejects such partitions.
- The operator and the cluster are two HelmReleases. Update the operator first.
- The OSDs share the SSD with Talos and, on the control plane, with etcd. Heavy
  writes slow down all of them.
