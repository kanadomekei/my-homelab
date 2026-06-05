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

The future Rook/Ceph target manifests are kept separately under
`home-server/gitops/storage/rook-ceph-target/`. They are not included in the
current cluster root. Their HelmReleases are suspended and their OSD device list
is empty by default, so they serve as a replacement-cluster baseline rather
than an active current-cluster change.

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

Current replacement-cluster overlay:

```text
home-server/clusters/plain-talos/
```

It renders the Rook/Ceph target and self-managed KubeVirt/CDI baseline for a
plain Kubernetes cluster, plus portable `apps` and `vm` namespaces. Validate it with
`home-server/scripts/validate-plain-cluster-bootstrap.sh` before adding more
platform components.

The validator rejects both `storageClassName: replicated` and chart value style
`storageClass: replicated` so current-cluster LINSTOR values cannot silently
enter the future plain overlay.

Garage has a future overlay at `home-server/clusters/plain-talos/garage/` that
replaces the current `replicated` values with `ceph-block`. It is now included
in the top-level future overlay.

Traefik has a future overlay at `home-server/clusters/plain-talos/traefik/`
that replaces the current ACME `replicated` storage value with `ceph-block`.
It is now part of the top-level future overlay together with
`home-server/secrets/traefik`. The remaining decision is whether to reuse the
current Cloudflare token or issue a separately scoped replacement-cluster token.

Observability has a future overlay at
`home-server/clusters/plain-talos/observability/` that replaces the active LGTM
values from `cozy.local` and LINSTOR-backed `replicated` storage to
`cluster.local` and `ceph-block`. It is now part of the top-level future
overlay.

Argo CD has a future overlay at `home-server/clusters/plain-talos/argocd/`.
It excludes the current `platform-apps-*` Application resources so the
replacement cluster does not immediately sync active current-cluster app paths.

Kite and Velero have future overlays at `home-server/clusters/plain-talos/kite/`
and `home-server/clusters/plain-talos/backup/`. Kite replaces the active
`replicated` SQLite PVC storage value with `ceph-block`; Velero keeps the
encrypted Cloudflare R2 credentials until replacement-cluster backup credentials
are rotated or separately scoped.

Portable app routing has a future overlay at
`home-server/clusters/plain-talos/apps-networking/`. It includes the
`home-lab-status` public/private Traefik smoke app from
`home-server/apps/networking`.

The equivalent GitHub Actions entry point is:

```text
Actions -> Validate platform migration
```

Use it after changes to future-cluster storage, virtualization, or migration
gate scripts. The live cluster gate is optional and read-only.

Live PVC summary checked on 2026-06-06 after Cozystack Monitoring retirement:

| StorageClass | PVC count | Requested |
| --- | ---: | ---: |
| `replicated` | 21 | 137.125Gi |

The Cozystack Monitoring retirement removed 14 `tenant-root` monitoring PVCs
from the previous inventory. The three `rook-ceph` `replicated` PVCs are the
current Rook/Ceph PoC OSD backing PVCs. They are part of the PoC and are not
production Ceph OSD devices.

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
| `traefik` | `traefik` | 128Mi | Filesystem | ACME state; back up before moving |
| `velero-restore-test` | `restore-data` | 1Gi | Filesystem | Test data only |
| `vm` | `vm-disk-kairos-vm-01-root` | 20Gi | Block | Direct KubeVirt Kairos VM disk |

## Repository Dependencies To Reduce

| Pattern | Current use | Target |
| --- | --- | --- |
| `apps.cozystack.io/v1alpha1` | Monitoring retired; remaining live Cozystack app resources are tenant/ingress related | Ordinary Helm/Kubernetes manifests |
| `cozystack.kubevirt` / `cozystack.kubevirt-cdi` | KubeVirt/CDI control plane ownership | Self-managed KubeVirt/CDI Helm or manifests |
| `tenant-root` | Existing Cozystack tenant resources, secrets, and any live resources waiting for pruning | Dedicated namespaces |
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
| `home-server/gitops/platform/private-traefik-ingressroutes.yaml` | Private route for the Cozystack dashboard | Replace the Cozystack dashboard with Kite/Headlamp/Rancher/Backstage/custom portal, then delete the legacy route entry |
| `home-server/gitops/observability/lgtm-values.yaml` | Current cluster DNS domain is `cozy.local` | Use the future plain Talos cluster domain, likely `cluster.local`, during replacement-cluster bootstrap |

The Cozystack Monitoring CR was removed from active GitOps manifests after LGTM
became the monitoring replacement. The generated `tenant-root` Grafana, Alerta,
VictoriaMetrics, VictoriaLogs Helm releases, workloads, and retained PVCs were
removed from the live cluster.

The empty Argo CD Applications for `home-server/apps/databases` and
`home-server/apps/storage` were removed because they did not manage resources
and only preserved an unnecessary `tenant-root` destination.

## Immediate Non-Destructive Actions

1. Do not create new Cozystack `VMInstance` / `VMDisk` resources.
2. Keep new VMs on direct KubeVirt manifests.
3. New Kairos VM generation defaults to `ceph-block`; legacy generated VM
   manifests that still use `replicated` should be recreated instead of edited
   in place.
4. Put new apps in dedicated namespaces instead of `tenant-root`. The
   `home-lab-status` networking smoke app has already moved to `apps`.
4. Prefer short Service DNS names inside the same namespace.
5. Keep the current Rook/Ceph PoC non-production. Do not make `ceph-block` the
   default or migrate durable workloads until a dedicated Ceph OSD target and
   restore-tested cutover plan exist.
6. `tenant-root/kairos-internal-01` has been replaced by `vm/kairos-vm-01`.
   New VM validation must use the `vm` namespace.
