# Cozystack Dependency Inventory

Generated from the current repository and cluster state on 2026-06-06.

This inventory is used to move toward ordinary Kubernetes with Rook/Ceph while
keeping the current Cozystack cluster stable.

To regenerate the live read-only inventory, run:

```bash
home-server/scripts/inventory-cozystack-dependencies.sh
home-server/scripts/storage-migration-status.sh
```

These scripts do not mutate cluster state. They scan repository references,
StorageClasses, PVCs, Cozystack CRDs/resources, KubeVirt/CDI resources,
Rook/Ceph PoC state, and the known Talos `r-linstor-data` partitions.

## Cluster-Level Dependencies

| Dependency | Current evidence | Migration action |
| --- | --- | --- |
| Cozystack Talos image | `ghcr.io/cozystack/cozystack/talos:v1.12.6` in Talos bootstrap values and node configs | Replace with plain Talos plus explicit extensions in the future cluster |
| Cluster domain | `cozy.local` | Prefer `cluster.local` in the future cluster; remove hardcoded domain references first |
| LINSTOR / DRBD / ZFS | LINSTOR StorageClasses and `r-linstor-data` partition | Replace with Rook/Ceph after data migration |
| Cozystack CRDs | `*.cozystack.io`, `apps.cozystack.io`, `backups.cozystack.io`, dashboard CRDs | Avoid adding new resources; retire after replacement cluster |
| Tenant namespace | `tenant-root` | Keep for existing Cozystack-owned resources only; new app and VM work uses purpose-specific namespaces such as `apps` and `vm` |
| Cozystack dashboard | `cozy-dashboard` and related private route | Replace with Kite/Headlamp/Rancher/Backstage/custom portal if needed |

## Current StorageClasses

Current production persistent workloads still use LINSTOR-backed
StorageClasses. A disposable Rook/Ceph PoC StorageClass also exists.

| StorageClass | Provisioner | Notes |
| --- | --- | --- |
| `replicated` | `linstor.csi.linbit.com` | Current default |
| `local` | `linstor.csi.linbit.com` | Local placement |
| `ceph-block` | `rook-ceph.rbd.csi.ceph.com` | Rook/Ceph PVC-backed PoC only |

Rook/Ceph PoC manifests are present under
`home-server/gitops/storage/rook-ceph-poc/`. The operator and cluster
HelmReleases are enabled for a non-destructive PVC-backed PoC and are running in
`rook-ceph`. The PoC intentionally uses LINSTOR-backed PVCs as OSD backing
storage, so it validates the Rook/Ceph API and CSI path without replacing the
current storage layer.

Validated PoC state:

```text
CephCluster: Ready / HEALTH_OK
CephBlockPool: Ready
StorageClass: ceph-block
PVC smoke: Bound, write/read OK
CDI DataVolume on ceph-block: Succeeded 100%
Temporary KubeVirt VM on ceph-block: Running / Ready
Observed OSD Pod placement: all current PoC OSD Pods scheduled on talos-70c40
```

CDI scratch space still defaults to `replicated`; that must move to Ceph before
LINSTOR retirement. The current PoC also does not validate host failure
tolerance because the OSD Pods are not spread across all nodes.

Current KubeVirt/CDI ownership checked on 2026-06-06:

| Component | Namespace | Current owner | Migration action |
| --- | --- | --- | --- |
| KubeVirt | `cozy-kubevirt` | Cozystack `Package cozystack.kubevirt` -> Flux `HelmRelease kubevirt` | Replace with self-managed KubeVirt install in the future plain cluster |
| CDI operator / CDI | `cozy-kubevirt-cdi` | Cozystack `Package cozystack.kubevirt-cdi` -> Flux HelmReleases | Replace with self-managed CDI install before LINSTOR retirement |
| CDI scratch storage | cluster-scoped `CDI cdi` / `CDIConfig config` | `CDI.spec.config.scratchSpaceStorageClass` unset, effective `CDIConfig.status.scratchSpaceStorageClass=replicated` | Configure scratch to a Ceph-backed StorageClass when CDI is self-managed, or if Cozystack exposes a safe chart value |

The current GitOps `platform-apps-*` Applications are intentionally scoped to
namespaced workload resources. Do not add the cluster-scoped `CDI` object there
as a workaround. If scratch storage must be changed before the replacement
cluster exists, make it an explicit platform change with a dedicated owner and
rollback plan.

Live PVC summary checked on 2026-06-06:

| StorageClass | PVC count | Requested |
| --- | ---: | ---: |
| `replicated` | 35 | 245.125Gi |

The three additional `replicated` PVCs are the current Rook/Ceph PoC OSD backing
PVCs in `rook-ceph`. They are part of the PoC and are not production Ceph OSD
devices.

## Current Physical Storage Inventory

All three nodes have a 512 GB NVMe disk. The large non-ephemeral partition is
already used by LINSTOR/ZFS.

| Node | Device | Size | Label | Detected content | Notes |
| --- | --- | ---: | --- | --- | --- |
| `talos-70c40` | `/dev/nvme0n1p5` | 365 GB | `r-linstor-data` | ZFS | Future Ceph OSD candidate after LINSTOR retirement |
| `talos-1bf2c` | `/dev/nvme0n1p5` | 365 GB | `r-linstor-data` | ZFS | Future Ceph OSD candidate after LINSTOR retirement |
| `talos-e39bb` | `/dev/nvme0n1p5` | 365 GB | `r-linstor-data` | ZFS | Future Ceph OSD candidate after LINSTOR retirement |

Do not unsuspend Rook/Ceph against these devices while the current Cozystack
cluster is still using LINSTOR. A production Rook/Ceph cutover requires a clean
backup/restore path and an explicit wipe/reassignment step.

## Current PVCs To Migrate

Current PVCs are all on `replicated`.

| Namespace | PVC | Size | Volume mode | Initial migration class |
| --- | --- | ---: | --- | --- |
| `garage` | `data-garage-0` | 10Gi | Filesystem | Critical object store |
| `garage` | `data-garage-1` | 10Gi | Filesystem | Critical object store |
| `garage` | `data-garage-2` | 10Gi | Filesystem | Critical object store |
| `garage` | `meta-garage-0` | 1Gi | Filesystem | Critical object store metadata |
| `garage` | `meta-garage-1` | 1Gi | Filesystem | Critical object store metadata |
| `garage` | `meta-garage-2` | 1Gi | Filesystem | Critical object store metadata |
| `kite` | `kite-storage` | 1Gi | Filesystem | Low risk |
| `observability` | `data-lgtm-loki-ingester-0` | 10Gi | Filesystem | Rebuildable / medium risk |
| `observability` | `data-lgtm-tempo-ingester-0` | 10Gi | Filesystem | Rebuildable / medium risk |
| `observability` | `lgtm-grafana` | 5Gi | Filesystem | Config/dashboard data |
| `observability` | `lgtm-minio` | 20Gi | Filesystem | Observability object data |
| `observability` | `storage-lgtm-mimir-alertmanager-0` | 1Gi | Filesystem | Rebuildable / medium risk |
| `observability` | `storage-lgtm-mimir-compactor-0` | 2Gi | Filesystem | Rebuildable / medium risk |
| `observability` | `storage-lgtm-mimir-ingester-0` | 2Gi | Filesystem | Rebuildable / medium risk |
| `observability` | `storage-lgtm-mimir-store-gateway-0` | 2Gi | Filesystem | Rebuildable / medium risk |
| `rook-ceph` | `pvc-osd-data-05j2bf` | 10Gi | Block | Rook/Ceph PoC OSD backing PVC |
| `rook-ceph` | `pvc-osd-data-15l9rl` | 10Gi | Block | Rook/Ceph PoC OSD backing PVC |
| `rook-ceph` | `pvc-osd-data-2tczpw` | 10Gi | Block | Rook/Ceph PoC OSD backing PVC |
| `tenant-root` | `alerta-db-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `alerta-db-2` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `grafana-db-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `grafana-db-2` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vlstorage-db-vlstorage-generic-0` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vlstorage-db-vlstorage-generic-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vmselect-cachedir-vmselect-longterm-0` | 2Gi | Filesystem | Cache |
| `tenant-root` | `vmselect-cachedir-vmselect-longterm-1` | 2Gi | Filesystem | Cache |
| `tenant-root` | `vmselect-cachedir-vmselect-shortterm-0` | 2Gi | Filesystem | Cache |
| `tenant-root` | `vmselect-cachedir-vmselect-shortterm-1` | 2Gi | Filesystem | Cache |
| `tenant-root` | `vmstorage-db-vmstorage-longterm-0` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vmstorage-db-vmstorage-longterm-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vmstorage-db-vmstorage-shortterm-0` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vmstorage-db-vmstorage-shortterm-1` | 10Gi | Filesystem | Cozystack monitoring |
| `traefik` | `traefik` | 128Mi | Filesystem | ACME state; back up before moving |
| `velero-restore-test` | `restore-data` | 1Gi | Filesystem | Test data only |
| `vm` | `vm-disk-kairos-vm-01-root` | 20Gi | Block | Direct KubeVirt Kairos VM disk |

## Repository Dependencies To Reduce

| Pattern | Current use | Target |
| --- | --- | --- |
| `apps.cozystack.io/v1alpha1` | Cozystack monitoring | Ordinary Helm/Kubernetes manifests |
| `cozystack.kubevirt` / `cozystack.kubevirt-cdi` | KubeVirt/CDI control plane ownership | Self-managed KubeVirt/CDI Helm or manifests |
| `tenant-root` | Cozystack monitoring, tenant secrets, dashboard/Grafana private routes | Dedicated namespaces |
| `*.svc.cozy.local` | Avoided in new manifests; current cluster still uses `cozy.local` as DNS domain | Short service DNS or `*.svc.cluster.local` in future cluster |
| `platform-apps-*` | Argo CD app names; legacy `cozystack-apps-*` names retired | Keep neutral names while workload directories move away from Cozystack |
| VM cleanup API egress | Ordinary CiliumNetworkPolicy in the `vm` namespace | Keep as normal Kubernetes/Cilium policy; Cozystack-specific policy label retired |
| `linstor.csi.linbit.com` | StorageClasses and PVCs | Rook/Ceph CSI |

## Remaining Active Manifest Assumptions

The cutover gate checks active workload and workflow paths under
`home-server/apps`, `home-server/gitops`, and `.github/workflows`. Markdown
runbooks and comments are excluded so this table tracks assumptions that can
affect live resources after GitOps sync.

| File | Remaining assumption | Retirement path |
| --- | --- | --- |
| `home-server/gitops/platform/monitoring.yaml` | Cozystack `Monitoring` app in `tenant-root` | Replace with self-managed LGTM/Prometheus/Grafana manifests before deleting the Cozystack monitoring app |
| `home-server/gitops/platform/private-traefik-ingressroutes.yaml` | Private routes for Cozystack Grafana/dashboard resources | Move the useful routes to self-managed services, then delete the legacy route entries |
| `home-server/gitops/kite/values.yaml` | Kite still reads Prometheus data from VictoriaMetrics in `tenant-root` | Point Kite to the self-managed observability stack once the query endpoint is validated |
| `home-server/gitops/observability/beyla-grafana-dashboard.yaml` | Dashboard CR is installed into the existing Cozystack Grafana operator namespace | Move dashboard ownership to the self-managed Grafana path or replace it with dashboard provisioning in the LGTM stack |
| `home-server/gitops/observability/lgtm-values.yaml` | Current cluster DNS domain is `cozy.local` | Use the future plain Talos cluster domain, likely `cluster.local`, during replacement-cluster bootstrap |

The empty Argo CD Applications for `home-server/apps/databases` and
`home-server/apps/storage` were removed because they did not manage resources
and only preserved an unnecessary `tenant-root` destination.

## Immediate Non-Destructive Actions

1. Do not create new Cozystack `VMInstance` / `VMDisk` resources.
2. Keep new VMs on direct KubeVirt manifests.
3. Put new apps in dedicated namespaces instead of `tenant-root`. The
   `home-lab-status` networking smoke app has already moved to `apps`.
4. Prefer short Service DNS names inside the same namespace.
5. Keep the current Rook/Ceph PoC non-production. Do not make `ceph-block` the
   default or migrate durable workloads until a dedicated Ceph OSD target and
   restore-tested cutover plan exist.
6. `tenant-root/kairos-internal-01` has been replaced by `vm/kairos-vm-01`.
   New VM validation must use the `vm` namespace.
