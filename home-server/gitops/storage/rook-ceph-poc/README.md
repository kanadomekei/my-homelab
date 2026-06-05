# Rook/Ceph PoC

This directory is the non-destructive starting point for replacing LINSTOR with
Rook/Ceph.

Operational runbook:

```text
home-server/runbooks/rook-ceph-poc.md
```

The operator HelmRelease is enabled. The cluster HelmRelease is enabled only for
a disposable PVC-backed PoC and must not claim host devices.

Current intent:

```text
Cozystack/LINSTOR remains active
Rook/Ceph operator is installed
Rook/Ceph cluster PoC uses small replicated PVCs as disposable OSDs
No host OSD devices are claimed
```

The `rook-ceph` namespace is explicitly labeled for privileged Pod Security.
Rook/Ceph monitor and OSD pods use hostPath-backed directories and storage
operations that are blocked by the default baseline policy. Keep this exception
limited to the Rook/Ceph namespace.

Live state checked on 2026-06-06 after the disposable cluster PoC was enabled:

- `rook-ceph` namespace exists;
- `rook-ceph` operator HelmRelease is ready;
- `rook-ceph-cluster` HelmRelease is ready;
- Rook/Ceph CRDs are installed;
- `CephCluster rook-ceph` is `Ready` / `HEALTH_OK`;
- `CephBlockPool ceph-blockpool` is `Ready`;
- `ceph-block` StorageClass exists and includes RBD CSI secret references;
- RBD CSI controller and nodeplugin pods are running;
- `ceph-block` smoke test successfully wrote `ceph-smoke-ok`;
- all current PVCs still use the LINSTOR-backed `replicated` StorageClass.

Disposable cluster PoC:

```text
OSD backing: 3 x 10Gi PVCs
PVC class:   replicated
Host disks:  not used
Purpose:     validate Rook/Ceph API, ceph-block StorageClass, and PVC binding
```

This intentionally layers Ceph on LINSTOR and is therefore not a production
storage design.

The PoC also manages a `Driver` CR for `rook-ceph.rbd.csi.ceph.com`. The
`ceph-block` StorageClass depends on this RBD CSI driver being registered by the
ceph-csi-operator.

The RBD CSI controller/nodeplugin ServiceAccounts and RBAC are managed in this
directory as well. In this PoC, the ceph-csi-operator generated workloads refer
to `rbd-ctrlplugin-sa` and `rbd-nodeplugin-sa`.

If `ceph-block` parameters need to change, delete unused PoC PVCs first and then
delete/recreate the StorageClass. Kubernetes does not allow in-place updates to
StorageClass parameters.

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

Before enabling host-device OSDs:

1. Select disposable devices, partitions, or a separate test cluster.
2. Confirm those devices do not contain LINSTOR data or any required data.
3. Update `cluster-values.yaml` with explicit OSD device selection.
4. Remove the disposable `storageClassDeviceSets` configuration.
5. Confirm the operator and current cluster are healthy.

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
