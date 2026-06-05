# Cozystack Dependency Inventory

Generated from the current repository and cluster state on 2026-06-05.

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

All current persistent workloads use LINSTOR-backed StorageClasses:

| StorageClass | Provisioner | Notes |
| --- | --- | --- |
| `replicated` | `linstor.csi.linbit.com` | Current default |
| `local` | `linstor.csi.linbit.com` | Local placement |

Rook/Ceph PoC manifests are present under
`home-server/gitops/storage/rook-ceph-poc/`, but both HelmReleases are
suspended. The `rook-ceph` namespace exists, no Rook/Ceph Pods are running, and
Rook/Ceph CRDs are not currently installed.

Live PVC summary checked on 2026-06-05:

| StorageClass | PVC count | Requested |
| --- | ---: | ---: |
| `replicated` | 32 | 215.125Gi |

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
| `tenant-root` | `alerta-db-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `alerta-db-2` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `grafana-db-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `grafana-db-2` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vlstorage-db-vlstorage-generic-0` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vlstorage-db-vlstorage-generic-1` | 10Gi | Filesystem | Cozystack monitoring |
| `tenant-root` | `vm-disk-kairos-internal-01-root` | 20Gi | Block | KubeVirt VM disk |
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

## Repository Dependencies To Reduce

| Pattern | Current use | Target |
| --- | --- | --- |
| `apps.cozystack.io/v1alpha1` | VM templates and Cozystack monitoring | KubeVirt direct manifests, ordinary app Helm charts |
| `tenant-root` | Cozystack monitoring, legacy validation VM, tenant secrets, legacy Garage CDI import | Dedicated namespaces |
| `*.svc.cozy.local` | Legacy generated VM, Traefik service URL, LGTM/Beyla endpoint | Short service DNS or `*.svc.cluster.local` in future cluster |
| `platform-apps-*` | Argo CD app names; legacy `cozystack-apps-*` names retired | Keep neutral names while workload directories move away from Cozystack |
| `policy.cozystack.io/allow-to-apiserver` | VM cleanup hook | Replace with normal NetworkPolicy/RBAC on vanilla cluster |
| `linstor.csi.linbit.com` | StorageClasses and PVCs | Rook/Ceph CSI |

## Immediate Non-Destructive Actions

1. Do not create new Cozystack `VMInstance` / `VMDisk` resources.
2. Keep new VMs on direct KubeVirt manifests.
3. Put new apps in dedicated namespaces instead of `tenant-root`. The
   `home-lab-status` networking smoke app has already moved to `apps`.
4. Prefer short Service DNS names inside the same namespace.
5. Keep Rook/Ceph PoC manifests suspended until a disposable storage target is
   chosen.
6. Treat `tenant-root/kairos-internal-01` as a legacy validation VM. The
   replacement `vm/kairos-vm-01` has verified internal Garage import,
   `active_boot`, and Tailscale SSH, so the old tenant-root copy can be removed
   after any final manual checks.
