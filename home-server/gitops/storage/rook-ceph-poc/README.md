# Rook/Ceph PoC

This directory is the non-destructive starting point for replacing LINSTOR with
Rook/Ceph.

Operational runbook:

```text
home-server/runbooks/rook-ceph-poc.md
```

The HelmReleases are intentionally suspended. Do not unsuspend them until a
disposable storage target has been selected and backups have been verified.

Current intent:

```text
Cozystack/LINSTOR remains active
Rook/Ceph PoC manifests exist in Git
Rook/Ceph installation is suspended
No OSD devices are claimed yet
```

Live state checked on 2026-06-05:

- `rook-ceph` namespace exists;
- `rook-ceph` and `rook-ceph-cluster` HelmReleases are both suspended;
- no Pods are running in `rook-ceph`;
- Rook/Ceph CRDs are not installed;
- all current PVCs still use the LINSTOR-backed `replicated` StorageClass.

Current disk finding:

- each node has `/dev/nvme0n1p5` labeled `r-linstor-data`;
- that partition is 365 GB and currently contains ZFS for LINSTOR;
- it is the likely future Ceph OSD target, but only after LINSTOR data has been
  migrated and the partition is explicitly wiped/reassigned.

Current backup gate:

- focused Velero backup `migration-test-20260605-193743` completed;
- PVC backup/restore smoke test
  `migration-smoke-data-20260605-195455` ->
  `migration-smoke-restore-20260605-200137` completed;
- a real Rook/Ceph PoC still needs a disposable storage target or separate test
  cluster.

Before enabling:

1. Select disposable devices, partitions, or a separate test cluster.
2. Confirm those devices do not contain LINSTOR data or any required data.
3. Update `cluster-values.yaml` with explicit OSD device selection.
4. Set `spec.suspend: false` on the operator HelmRelease first.
5. Install the cluster only after the operator is healthy.
6. Keep the cluster HelmRelease suspended until the operator is healthy.

Smoke test template after `ceph-block` exists:

```text
home-server/gitops/storage/rook-ceph-poc/smoke-test/ceph-block-smoke.yaml
```

Before production cutover:

1. Run application-level backups for workloads that matter.
2. Restore into Ceph-backed PVCs and verify application behavior.
3. Stop workloads that still depend on LINSTOR.
4. Wipe/reassign `r-linstor-data` only after explicit approval.
5. Enable Rook/Ceph OSDs with explicit device selectors.

Do not enable `useAllDevices: true` on the current cluster.
