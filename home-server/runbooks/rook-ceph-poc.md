# Rook/Ceph Disposable PoC

This runbook describes how to validate Rook/Ceph without risking the current
Cozystack/LINSTOR cluster.

## Current Position

Rook/Ceph manifests already exist at:

```text
home-server/gitops/storage/rook-ceph-poc/
```

The operator and cluster HelmReleases are enabled for a non-destructive,
PVC-backed PoC.

```text
Cozystack/LINSTOR remains the active storage layer
Rook/Ceph manifests are present in Git
Rook operator and CRDs are installed
CephCluster is installed as a disposable PVC-backed PoC
No host OSD device is claimed
```

Live state checked on 2026-06-06:

```text
rook-ceph namespace: exists
rook-ceph HelmRelease: Ready=True, operator installed
rook-ceph-cluster HelmRelease: Ready=True, PVC-backed cluster installed
rook-ceph pods: mon/mgr/osd/exporter/crashcollector/RBD CSI running
Rook/Ceph CRDs: installed
CephCluster: Ready, HEALTH_OK
CephBlockPool ceph-blockpool: Ready
Ceph StorageClass: ceph-block
Current default StorageClass: replicated, provisioned by linstor.csi.linbit.com
Current PVC footprint: 35 PVCs, 245.125Gi requested on replicated
```

The current PoC intentionally layers Ceph on LINSTOR-backed PVCs. This validates
Rook/Ceph APIs, CSI registration, `ceph-block`, and basic PVC binding only. It
is not a production storage design.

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

## Current PVC-Backed PoC

The current GitOps configuration uses:

```text
OSD backing: 3 x 10Gi PVCs
PVC class:   replicated
Ceph class:  ceph-block
Host disks:  not used
```

Important implementation notes:

- `rook-ceph` is labeled with privileged Pod Security because Rook/Ceph and
  Ceph CSI use hostPath and privileged storage operations.
- `csi-rbd-driver.yaml` registers `rook-ceph.rbd.csi.ceph.com`.
- `csi-rbd-rbac.yaml` provides the `rbd-ctrlplugin-sa` and
  `rbd-nodeplugin-sa` ServiceAccounts/RBAC used by the ceph-csi-operator
  generated workloads.
- `ceph-block` must include explicit references to `rook-csi-rbd-provisioner`
  and `rook-csi-rbd-node`; overriding the StorageClass `parameters` without
  those references causes `provided secret is empty` during PVC provisioning.
- If StorageClass parameters need to change, delete only unused PoC PVCs first,
  then delete/recreate `ceph-block`; Kubernetes forbids in-place updates to
  StorageClass parameters.

Validated on 2026-06-06:

```text
CephCluster rook-ceph: Ready / HEALTH_OK
CephBlockPool ceph-blockpool: Ready
RBD CSI controller: Available
RBD CSI nodeplugin: 3/3 available
ceph-block smoke PVC: Bound
smoke pod output: ceph-smoke-ok
CDI DataVolume on ceph-block: Succeeded 100%
KubeVirt VM on ceph-block DataVolume: Running / Ready=True
Observed OSD Pod placement: all current PoC OSD Pods scheduled on talos-70c40
```

The KubeVirt smoke VM used a 20Gi block-mode `ceph-block` DataVolume imported
from the internal Garage Service URL. A 1Gi guest could not schedule because
the current cluster has high reserved memory. Re-running the smoke VM with a
256Mi guest succeeded. This validates the storage and KubeVirt path, but it is
not a sizing recommendation for real Kairos VMs.

One remaining LINSTOR dependency was observed: CDI created its scratch PVC on
the current `replicated` default StorageClass. The final imported disk was on
`ceph-block`, but a complete LINSTOR retirement must also move CDI scratch space
to a Ceph-backed StorageClass.

Check the effective CDI scratch setting with:

```bash
kubectl --kubeconfig kubeconfig get cdi cdi \
  -o custom-columns='NAME:.metadata.name,SCRATCH_CLASS:.spec.config.scratchSpaceStorageClass,HELMRELEASE:.metadata.labels.helm\.toolkit\.fluxcd\.io/name'

kubectl --kubeconfig kubeconfig get cdiconfig config \
  -o custom-columns='NAME:.metadata.name,STATUS_SCRATCH_CLASS:.status.scratchSpaceStorageClass'
```

Current result:

```text
CDI spec scratchSpaceStorageClass: <unset>
CDIConfig status scratchSpaceStorageClass: replicated
CDI owner: Cozystack Package cozystack.kubevirt-cdi via Flux HelmRelease kubevirt-cdi
```

Do not add the cluster-scoped `CDI` object to a namespaced workload Argo CD
Application as a shortcut. Treat CDI scratch as a platform/bootstrap setting:
either configure it through the Cozystack-managed CDI chart if a safe value is
available, or set it when KubeVirt/CDI is self-managed in the replacement
plain Kubernetes cluster.

## Cutover Gate Script

Use the read-only gate script before discussing any destructive storage cutover:

```bash
home-server/scripts/ceph-cutover-gate.sh
```

It checks the live cluster for:

- `ceph-block` StorageClass and Rook/Ceph health;
- default StorageClass;
- remaining LINSTOR-backed PVCs;
- whether the current Ceph OSDs are only PVC-backed PoC OSDs;
- OSD placement across nodes;
- CDI scratch StorageClass;
- KubeVirt/CDI ownership;
- remaining Cozystack app resources and `tenant-root`;
- Velero migration backup/restore evidence;
- Argo CD application health;
- repository references to Cozystack/LINSTOR/`tenant-root` assumptions.

Current expected result on this cluster is not all green. As of 2026-06-06 the
gate correctly reports PASS for `ceph-block`, Rook/Ceph health, Velero
`migration-test` backup/restore evidence, and Argo CD health, but FAIL for the
remaining Cozystack/LINSTOR/tenant-root dependencies.

For automation, run it in strict mode:

```bash
STRICT=true home-server/scripts/ceph-cutover-gate.sh
```

Strict mode exits non-zero if any FAIL gate remains.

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

Validated on 2026-06-06:

```text
DataVolume: ceph-dv-smoke
Source:     http://garage.garage:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-home.1/ubuntu-24.04-v3.7.2-home.1.qcow2
PVC:        ceph-dv-smoke
Class:      ceph-block
Mode:       Block
Size:       20Gi
Result:     Succeeded / 100%
```

Then a temporary direct KubeVirt VM was started from that DataVolume:

```text
VM:      ceph-kubevirt-smoke
VMI:     Running / Ready=True
Node:    talos-e39bb
Disk:    ceph-dv-smoke, ceph-block, block-mode PVC
Memory:  256Mi guest, about 525Mi launcher Pod request
```

Cleanup used:

```bash
kubectl --kubeconfig kubeconfig -n vm delete vm ceph-kubevirt-smoke
kubectl --kubeconfig kubeconfig -n vm delete dv ceph-dv-smoke
```

Do not treat this as production cutover approval. The current Ceph cluster is
still backed by LINSTOR PVCs, and CDI scratch space still defaults to
`replicated`. The current OSD Pod placement also does not validate host-level
failure tolerance because the PoC OSD Pods are not spread across all nodes.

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
