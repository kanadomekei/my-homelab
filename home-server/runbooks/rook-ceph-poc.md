# Rook/Ceph Disposable PoC

This runbook describes how to validate Rook/Ceph without risking the current
Cozystack/LINSTOR cluster.

## Current Position

Rook/Ceph manifests already exist at:

```text
home-server/gitops/storage/rook-ceph-poc/
```

The operator HelmRelease is enabled for a non-destructive PoC. The Ceph cluster
HelmRelease is intentionally suspended. This is deliberate.

```text
Cozystack/LINSTOR remains the active storage layer
Rook/Ceph manifests are present in Git
Rook operator and CRDs may be installed
CephCluster is not installed by default
No OSD device is claimed
```

Live state checked on 2026-06-05:

```text
rook-ceph namespace: exists
rook-ceph HelmRelease: Ready=True, operator installed
rook-ceph-cluster HelmRelease: suspended
rook-ceph pods: rook-ceph-operator and ceph-csi-controller-manager running
Rook/Ceph CRDs: installed
CephCluster resources: none
Ceph mon/mgr/osd pods: none
Ceph StorageClasses: none
Current default StorageClass: replicated, provisioned by linstor.csi.linbit.com
Current PVC footprint: 32 PVCs, 215.125Gi requested, all on replicated
```

Do not unsuspend the Rook/Ceph cluster HelmRelease on the current cluster until
a disposable storage target has been selected.

## Why A Disposable Target Is Required

The current nodes do not have an unused large disk.

Observed current target candidate:

| Node | Device | Size | Current content | Current role |
| --- | --- | ---: | --- | --- |
| `talos-70c40` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |
| `talos-1bf2c` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |
| `talos-e39bb` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |

Those partitions are good future Ceph OSD candidates, but only after LINSTOR
data has been migrated, verified, and explicitly wiped. They are not disposable
today.

## Recommended PoC Options

Use one of these before touching current LINSTOR data.

| Option | When to use | Notes |
| --- | --- | --- |
| Parallel Talos test cluster | Best default if hardware is available | Most realistic and least risky |
| One disposable node with a spare disk | Good for storage behavior testing | Use explicit device selectors |
| Extra disk added to each current node | Good if hardware can be added | Keep LINSTOR partition untouched |
| Loop devices or files | Only for basic install smoke tests | Do not treat performance or durability results as meaningful |
| Ceph on LINSTOR-backed PVCs | Avoid except for very narrow API smoke tests | This layers replicated storage on replicated storage |

For this home cloud, the preferred production direction is a parallel or
rebuilt plain Talos cluster with dedicated Ceph OSD devices.

## Preflight Checklist

Before enabling anything:

1. Confirm the target is disposable.
2. Confirm the target does not contain LINSTOR, Garage, VM, or monitoring data.
3. Confirm Velero restore smoke tests still pass.
4. Update `cluster-values.yaml` with explicit devices.
5. Keep `useAllDevices: false`.
6. Install the Rook operator first.
7. Install the Ceph cluster only after the operator is healthy.

Useful checks:

```bash
kubectl --kubeconfig kubeconfig get storageclass
kubectl --kubeconfig kubeconfig get pvc -A
home-server/scripts/storage-migration-status.sh
talosctl --talosconfig talosconfig -e 192.168.11.10 -n 192.168.11.10 get discoveredvolume
talosctl --talosconfig talosconfig -e 192.168.11.10 -n 192.168.11.3 get discoveredvolume
talosctl --talosconfig talosconfig -e 192.168.11.10 -n 192.168.11.11 get discoveredvolume
```

## Enabling In A Disposable Environment

Use this sequence only after selecting a disposable target.

1. Update `home-server/gitops/storage/rook-ceph-poc/cluster-values.yaml`:

```yaml
cephClusterSpec:
  storage:
    useAllNodes: false
    useAllDevices: false
    nodes:
      - name: talos-test-node-1
        devices:
          - name: /dev/disk/by-id/<disposable-disk-id>
```

2. Unsuspend only the operator first:

```yaml
spec:
  suspend: false
```

3. Wait for the operator:

```bash
kubectl --kubeconfig kubeconfig -n rook-ceph get pods
kubectl --kubeconfig kubeconfig -n rook-ceph get helmrelease rook-ceph
```

4. Unsuspend the cluster HelmRelease:

```yaml
spec:
  suspend: false
```

5. Wait for Ceph:

```bash
kubectl --kubeconfig kubeconfig -n rook-ceph get cephcluster
kubectl --kubeconfig kubeconfig -n rook-ceph get pods
kubectl --kubeconfig kubeconfig get storageclass
```

## Success Gates

The PoC is not useful until these checks pass.

### 1. Rook Operator

Expected:

- operator Deployment is available;
- HelmRelease is ready;
- no repeated crash loops.

```bash
kubectl --kubeconfig kubeconfig -n rook-ceph get deploy,pods
```

### 2. Ceph Cluster

Expected:

- `CephCluster` is `Ready`;
- Ceph health is `HEALTH_OK`, or any warning is understood and documented;
- OSD count matches the disposable devices selected.

```bash
kubectl --kubeconfig kubeconfig -n rook-ceph get cephcluster -o wide
kubectl --kubeconfig kubeconfig -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl --kubeconfig kubeconfig -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
```

If the toolbox is not installed, deploy it only in the PoC environment.

### 3. PVC Smoke Test

Create a disposable PVC on the Ceph block StorageClass and verify write/read.

```bash
kubectl --kubeconfig kubeconfig create namespace ceph-smoke
kubectl --kubeconfig kubeconfig apply -f home-server/gitops/storage/rook-ceph-poc/smoke-test/ceph-block-smoke.yaml
kubectl --kubeconfig kubeconfig -n ceph-smoke logs -f pod/ceph-smoke-writer
```

Expected output:

```text
ceph-smoke-ok
```

### 4. KubeVirt / CDI DataVolume

Validate that CDI can import into a Ceph-backed disk.

Minimum expected result:

- DataVolume reaches `Succeeded`;
- PVC is bound on `ceph-block`;
- a tiny VM can boot or at least attach the disk.

This matters because the target VM direction is direct KubeVirt with Ceph-backed
disks, not Cozystack `VMInstance` / `VMDisk`.

### 5. Garage On Ceph PVCs

Optional but useful:

- deploy a temporary Garage instance using Ceph-backed PVCs;
- upload and read a small object;
- verify the Pod can be rescheduled without data loss.

### 6. Velero Restore

Run a backup/restore smoke test where the source or target PVC uses Ceph.

The restore test must verify file content, not only resource creation.

## Cleanup

For a disposable namespace smoke test:

```bash
kubectl --kubeconfig kubeconfig delete namespace ceph-smoke
```

For the Rook/Ceph PoC environment:

1. Delete PoC workloads first.
2. Delete Ceph cluster resources.
3. Wait for OSD cleanup jobs if configured.
4. Remove only the disposable OSD data.
5. Do not wipe any device unless it was explicitly selected as disposable.

## Production Cutover Gate

Production cutover from LINSTOR to Rook/Ceph requires explicit approval and a
separate runbook. Minimum gates:

1. Current workloads are backed up.
2. At least one restore into disposable storage has passed.
3. App-level data verification has passed.
4. Current LINSTOR PVC inventory is mapped to replacement Ceph PVCs.
5. A rollback path is documented.
6. `r-linstor-data` wipe/reassignment is explicitly approved.

Until then, Rook/Ceph remains a PoC track only.
