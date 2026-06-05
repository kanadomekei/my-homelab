# Rook/Ceph PoC

This directory is the non-destructive starting point for replacing LINSTOR with
Rook/Ceph.

The HelmReleases are intentionally suspended. Do not unsuspend them until a
disposable storage target has been selected and backups have been verified.

Current intent:

```text
Cozystack/LINSTOR remains active
Rook/Ceph PoC manifests exist in Git
Rook/Ceph installation is suspended
No OSD devices are claimed yet
```

Before enabling:

1. Run and document a Velero restore test.
2. Select disposable devices, partitions, or a separate test cluster.
3. Confirm those devices do not contain LINSTOR data or any required data.
4. Update `cluster-values.yaml` with explicit OSD device selection.
5. Set `spec.suspend: false` on the operator HelmRelease first.
6. Install the cluster only after the operator is healthy.

Do not enable `useAllDevices: true` on the current cluster.

