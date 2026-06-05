# Cozystack to Vanilla Kubernetes Migration

## Goal

Move from the current Cozystack-centered home cloud to a more conventional
Kubernetes platform where each component is selected and operated explicitly.

The primary motivation is control:

- choose the storage stack directly, with Rook/Ceph as the target;
- avoid relying on Cozystack-specific CRDs for long-lived workloads;
- keep GitOps manifests portable across ordinary Kubernetes clusters;
- make each platform component replaceable independently.

This is not an emergency migration. The current Cozystack cluster is useful and
should remain stable while the replacement design is validated.

## Current Cozystack Dependencies

The current cluster depends on Cozystack in several layers.

| Area | Current dependency | Migration target |
| --- | --- | --- |
| Talos image | `ghcr.io/cozystack/cozystack/talos:v1.12.6` | Plain Talos image with explicitly selected extensions |
| Cluster DNS domain | `cozy.local` | Prefer `cluster.local`, or keep `cozy.local` only if compatibility is required |
| Storage | LINSTOR / DRBD / ZFS via Cozystack | Rook/Ceph |
| Default StorageClass | `replicated` from LINSTOR | `ceph-block` or another explicit Rook/Ceph class |
| Local StorageClass | `local` from LINSTOR | Optional local-path or Ceph single-replica class |
| Tenant namespace | `tenant-root` | Platform-owned namespaces such as `apps`, `vm`, `observability`, `garage` |
| VM simple API | Cozystack `VMDisk` / `VMInstance` | Direct KubeVirt `DataVolume` / `VirtualMachine` |
| KubeVirt/CDI control plane | Cozystack Packages `cozystack.kubevirt` and `cozystack.kubevirt-cdi` | Self-managed KubeVirt/CDI install |
| Monitoring | Cozystack Monitoring plus LGTM evaluation | Self-managed kube-prometheus-stack or LGTM |
| Built-in dashboard | Cozystack Dashboard | Kite, Headlamp, Rancher, Backstage, or custom portal |
| GitOps bootstrap | Cozystack Flux | Explicit Flux or Argo CD bootstrap |
| Service DNS references | `*.svc.cozy.local` | `*.svc.cluster.local`, or no cluster-domain hardcoding |

Already portable or mostly portable:

- Traefik and Cloudflare Tunnel manifests;
- private ingress through Tailscale and Traefik;
- Knative manifests;
- Garage HelmRelease and image catalog model;
- Kairos VM manifests that use direct KubeVirt resources;
- Velero with Cloudflare R2;
- GitHub Actions resource-generation workflows.

Short-term enforcement:

- the GitHub Actions buttons that generated Cozystack `VMDisk` / `VMInstance`
  resources have been removed;
- the legacy Cozystack VM generator now requires
  `ALLOW_LEGACY_COZYSTACK_VM=true`;
- new VM work should go through the direct KubeVirt Kairos workflow or a future
  direct KubeVirt template.
- new normal app/ingress templates target the `apps` namespace instead of
  `tenant-root`.
- new Kairos/KubeVirt VM workflows default to the `vm` namespace instead of
  `tenant-root`.
- direct KubeVirt VM manifests are portable, but the current KubeVirt and CDI
  control plane is still installed by Cozystack-owned HelmReleases. Treat this
  as a remaining platform dependency, not as a workload-level dependency.

Current migration rule:

- keep the current Cozystack cluster stable;
- do not add new long-lived workloads through Cozystack-specific app APIs;
- place new app, ingress, VM, and Garage work on ordinary Kubernetes manifests
  where practical;
- keep replacement-cluster manifests outside the current GitOps root until a
  rebuild or parallel-cluster window exists.

The current cluster root remains:

```text
home-server/kustomization.yaml
```

The future plain cluster overlay is separate:

```text
home-server/clusters/plain-talos/
```

That overlay currently includes the replacement storage and virtualization
control-plane baseline, Garage, Traefik, observability, Argo CD, Kite, Velero,
portable networking apps, and workload namespaces:

```text
apps / vm namespaces
Garage target overlay, with ceph-block values
Traefik target overlay, with ceph-block values
LGTM observability target overlay, with cluster.local and ceph-block values
Argo CD target overlay, without current-cluster Application resources
Kite target overlay, with ceph-block values
Velero target overlay, with encrypted R2 credentials
Portable networking app routes
Rook/Ceph target, suspended by default
Self-managed KubeVirt/CDI, with CDI scratch on ceph-block
```

Do not add current-cluster app directories to this overlay until their storage
values have been converted away from LINSTOR-backed classes. Several active
components still use `storageClass: replicated` or `storageClassName:
replicated` for the current Cozystack cluster.

Garage now has a replacement-cluster overlay at
`home-server/clusters/plain-talos/garage/` that renders the ordinary Garage Helm
base with `ceph-block` storage values. It is now included in the top-level
plain overlay.

Traefik has a replacement-cluster overlay at
`home-server/clusters/plain-talos/traefik/` that renders the ordinary Traefik
Helm base with `ceph-block` storage values. It is now included in the top-level
plain overlay together with the existing SOPS-managed Cloudflare token secret.
Before rebuilding the cluster, decide whether to keep that token or replace it
with a separately scoped replacement-cluster token.

Observability has a replacement-cluster overlay at
`home-server/clusters/plain-talos/observability/` that renders the current LGTM
base with `cluster.local` DNS assumptions and `ceph-block` storage values.

Argo CD has a replacement-cluster overlay at
`home-server/clusters/plain-talos/argocd/`. It intentionally excludes the
current `platform-apps-*` Application resources because those still point at
active current-cluster app paths. Reintroduce replacement-cluster Applications
after app and VM paths are fully portable.

Kite and Velero have replacement-cluster overlays at
`home-server/clusters/plain-talos/kite/` and
`home-server/clusters/plain-talos/backup/`. Kite replaces its SQLite PVC
storage class with `ceph-block`; Velero reuses the encrypted R2 credential
secret until replacement-cluster backup credentials are separately scoped.

Networking app routes have a replacement-cluster overlay at
`home-server/clusters/plain-talos/apps-networking/`. It includes the portable
`home-lab-status` public/private smoke app from `home-server/apps/networking`.

Validate it without applying:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The same render/scan check is available from GitHub Actions:

```text
Actions -> Validate platform migration
```

The default job validates only Git-rendered manifests. The optional
`include_cluster_gate=true` path also runs the read-only live cutover gate when
`HOME_CLUSTER_KUBECONFIG_B64` is configured for the runner.

## Target Architecture

The target platform should be ordinary Kubernetes on Talos:

```text
Talos Linux
  -> Kubernetes
  -> CNI
  -> Rook/Ceph
  -> KubeVirt + CDI
  -> Traefik
  -> Tailscale Operator
  -> Cloudflare Tunnel
  -> Argo CD or Flux
  -> Observability stack
  -> Garage
  -> Apps / Knative / VMs
```

Recommended target choices:

| Layer | Recommendation |
| --- | --- |
| OS | Plain Talos Linux |
| Kubernetes bootstrap | Talos machine configs managed from Git |
| CNI | Keep current CNI initially if possible; otherwise choose Cilium deliberately |
| Storage | Rook/Ceph |
| VM | KubeVirt direct manifests |
| Container image / VM artifact store | Garage |
| Public ingress | Cloudflare Tunnel -> Traefik |
| Private ingress | Tailscale -> Traefik |
| GitOps | Argo CD as the app control plane, Flux only if needed for HelmRelease workflow |
| Observability | kube-prometheus-stack or LGTM, selected explicitly |
| Backup | Velero to Cloudflare R2 plus Ceph-aware recovery notes |

## Rook/Ceph Storage Design

Rook/Ceph should replace LINSTOR as the durable replicated storage layer.

Rook/Ceph can consume raw disks, raw partitions, LVM logical volumes, or
block-mode PVCs. For this cluster, the cleanest long-term option is to give
Ceph a dedicated raw partition or disk per node.

Current disk layout:

```text
EPHEMERAL       Talos/Kubernetes ephemeral data, about 129GiB
r-linstor-data  LINSTOR backing partition, about 365GiB
```

Observed storage device inventory on 2026-06-05:

| Node | Device | Size | Current content | Current role |
| --- | --- | --- | --- | --- |
| `talos-70c40` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |
| `talos-1bf2c` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |
| `talos-e39bb` | `/dev/nvme0n1p5` | 365 GB | ZFS | LINSTOR backing partition |

No unused physical disk or unused large partition was found in the current
cluster. The existing 365 GB partition on each node is the natural future Ceph
OSD target, but it cannot be handed to Rook/Ceph while LINSTOR is still serving
current PVCs.

Target disk layout options:

| Option | Description | Pros | Cons |
| --- | --- | --- | --- |
| Reuse `r-linstor-data` | Stop LINSTOR and reformat the existing partition for Ceph OSDs | No hardware change; uses existing reserved space | Requires migration and wipe of existing LINSTOR data |
| Add second disk per node | Keep OS disk separate and use a new disk for Ceph | Cleanest operational model | Requires hardware changes |
| Use EPHEMERAL space | Run Ceph on files or loop devices under Talos ephemeral | Useful for PoC only | Not recommended for durable storage |
| Block PVC backed by LINSTOR | Run Ceph on top of LINSTOR-provided PVCs | Easy PoC without wiping data | Layering replicated storage on replicated storage is complex and inefficient |

Recommended path:

1. Run a Rook/Ceph PoC on a disposable test device or test partition first.
2. Do not run production Ceph OSDs on top of LINSTOR-backed PVCs.
3. For production, migrate data away from LINSTOR, wipe `r-linstor-data`, and
   dedicate it to Ceph OSDs.

Initial Ceph StorageClasses:

| StorageClass | Backend | Use |
| --- | --- | --- |
| `ceph-block` | RBD | Default PVCs, databases, Garage PVCs, KubeVirt disks |
| `ceph-filesystem` | CephFS | Shared RWX workloads if needed |
| `ceph-bucket` | RGW object bucket claims, optional | Only if replacing or complementing Garage |

For KubeVirt, prefer RBD-backed block storage for VM disks.

## Migration Strategy

Use a staged migration. Do not replace the storage layer and the cluster
distribution in one step.

### Phase 0: Freeze New Cozystack Dependencies

Stop adding new Cozystack-specific APIs unless there is no practical
alternative.

- Prefer KubeVirt direct manifests over Cozystack `VMInstance`.
- Prefer ordinary `Deployment`, `Service`, `IngressRoute`, and Knative
  manifests for apps.
- Avoid hardcoding `tenant-root` and `*.svc.cozy.local` in new templates.
- New Kairos VM generation defaults to `ceph-block`. Existing generated VM
  manifests may still use `replicated`; recreate or explicitly migrate those
  VMs instead of editing immutable DataVolume storage in place.
- Add migration notes whenever a new manifest still depends on Cozystack.

### Phase 1: Make Workloads Portable

Remove avoidable Cozystack assumptions from existing GitOps code.

Tasks:

- Replace `*.svc.cozy.local` hardcoding with short Service DNS names where
  possible.
- Introduce variables for namespace names instead of assuming `tenant-root`.
- Move normal apps into purpose-specific namespaces.
- Keep VM workflows on direct KubeVirt for Kairos and future VM work.
- Inventory all `apps.cozystack.io` resources and decide whether each should be
  deleted, migrated, or replaced by ordinary Kubernetes resources.

### Phase 2: Build Rook/Ceph PoC

Create a non-production Rook/Ceph environment before touching current storage.

Possible PoC choices:

- temporary single-node test cluster;
- separate spare disk/partition on one node;
- new replacement cluster built beside the current cluster.

PoC success criteria:

- Rook operator is Healthy;
- Ceph cluster reaches `HEALTH_OK` or a clearly understood warning state;
- `ceph-block` StorageClass can create and delete PVCs;
- snapshot support works if required;
- KubeVirt can import a small test DataVolume into `ceph-block`;
- Garage can run on Ceph-backed PVCs;
- Velero backup and restore test is documented.

Validated on 2026-06-06 in the current PVC-backed disposable PoC:

- Rook operator is Ready;
- Ceph cluster is Ready / `HEALTH_OK`;
- `ceph-block` can provision a disposable PVC;
- a write/read smoke Pod on `ceph-block` printed `ceph-smoke-ok`;
- CDI imported the current Kairos qcow2 from the internal Garage Service URL
  into a 20Gi `ceph-block` block DataVolume;
- a temporary direct KubeVirt VM started from that `ceph-block` DataVolume and
  reached `Running / Ready=True`.

Remaining caveat: CDI scratch space still resolves to the current
`replicated` default StorageClass. Before LINSTOR retirement, CDI must be
configured so scratch PVCs also use a Ceph-backed class.

Current CDI ownership matters here. `CDI cdi` is cluster-scoped and currently
owned by the Cozystack `cozystack.kubevirt-cdi` Package through Flux
HelmReleases in `cozy-kubevirt-cdi`. The `platform-apps-*` Argo CD Applications
manage namespaced workload resources and should not take ownership of this
cluster-scoped CDI object. The durable fix is either:

- expose and set `scratchSpaceStorageClass: ceph-block` through the current
  Cozystack-managed CDI chart, if Cozystack supports that value safely; or
- install KubeVirt/CDI explicitly in the replacement/plain cluster and manage
  CDI config there with the rest of the platform bootstrap.

The current PVC-backed PoC also does not validate real Ceph failure domains:
the observed OSD Pods are scheduled on one node. A production or cutover PoC
must use dedicated OSD devices or partitions spread across nodes.

There are now two Rook/Ceph GitOps tracks:

| Track | Path | Purpose | Current-cluster status |
| --- | --- | --- | --- |
| Disposable PoC | `home-server/gitops/storage/rook-ceph-poc/` | Validate Rook/Ceph API, CSI, DataVolume, and VM paths without wiping disks | Included in current GitOps and intentionally backed by small LINSTOR PVCs |
| Target storage | `home-server/gitops/storage/rook-ceph-target/` | Future plain cluster storage baseline with real OSD devices | Not included in current GitOps; HelmReleases are suspended |

Do not promote the target storage directory into the current root until OSD
devices are approved and LINSTOR data migration or discard has been completed.

### Phase 3: Build the Vanilla Kubernetes Cluster

Create the replacement cluster explicitly.

Key decisions:

- whether to rebuild the same nodes in place or create a parallel cluster;
- whether to keep the API endpoint `192.168.11.10` or introduce a real VIP/load
  balancer;
- whether the cluster domain becomes `cluster.local`;
- which CNI is used;
- how Rook/Ceph OSD devices are assigned;
- whether Flux remains, Argo CD becomes primary, or both are used with clear
  boundaries.

Recommended approach:

1. Prefer a parallel cluster if hardware allows it.
2. If hardware does not allow it, back up everything and do an in-place rebuild
   only after restore tests pass.
3. Bootstrap only the platform layers first: CNI, Rook/Ceph, Traefik, Tailscale,
   Argo CD/Flux, and Velero.
4. Migrate apps after storage and ingress are proven.

### Phase 4: Data Migration

Move persistent data deliberately.

Current backup gate status:

- Velero BackupStorageLocation `default` is reachable and `Available`;
- daily backups after 2026-06-02 are `PartiallyFailed`;
- failures are mainly Kopia repository initialization errors for namespaces
  such as `tenant-root`, `observability`, and `argocd`;
- `garage`, `kite`, `traefik`, and `velero-restore-test` have successful
  recent Kopia maintenance and successful PodVolumeBackup entries;
- the migration must not proceed until a clean migration backup and restore
  test succeeds.

Use the `migration-test` BackupStorageLocation for validation. It writes to
the separate R2 prefix `home-cloud-migration-test`, so migration testing does
not depend on the current daily backup repository state.

Validated so far:

- `migration-test-20260605-193743` completed successfully;
- all PodVolumeBackups completed for `garage`, `kite`, `traefik`, and
  `velero-restore-test`;
- `migration-smoke-data-20260605-195455` completed a PVC file-system backup
  for a disposable test PVC;
- `migration-smoke-restore-20260605-200137` restored that PVC into
  `velero-smoke-restore`;
- the restored marker file `velero-smoke-20260605` was readable from the
  restored PVC.

The restore smoke test passed, but it also exposed a Cozystack/Kube-OVN restore
caveat: restored Pods may carry stale CNI runtime annotations. In the smoke
test, the restored Pod initially hit a Kube-OVN `AddressConflict`; removing the
stale `k8s.v1.cni.cncf.io/*` and `ovn.kubernetes.io/*` annotations allowed it
to start and let Velero finish the PodVolumeRestore. For real migrations, strip
runtime CNI annotations with a restore modifier or recreate Pods from GitOps
after restoring PVC data.

For each PVC-backed service:

1. identify owner namespace, PVC, StorageClass, and backup method;
2. take an application-consistent backup;
3. restore into a Ceph-backed PVC;
4. start the app on the new PVC;
5. verify application-level behavior;
6. only then remove the old LINSTOR resource.

Suggested order:

1. stateless apps and ingress;
2. observability dashboards/configs;
3. Garage, after object backups are verified;
4. databases;
5. KubeVirt VM disks.

### Phase 5: Cutover

Move traffic after workloads are proven.

Cutover checklist:

- Cloudflare Tunnel points to Traefik in the new cluster;
- Tailscale private Traefik Service has a new stable tailnet IP or DNS record;
- `*.internal.kanadome.com` DNS is updated if the Tailscale IP changes;
- Argo CD/Flux shows Synced/Healthy;
- Velero backup runs successfully on the new cluster;
- old Cozystack dashboard and old tenant ingress are not used.

### Phase 6: Retire Cozystack

Retire only after the new cluster is stable.

- remove Cozystack-specific VM workflows;
- remove `apps.cozystack.io` templates;
- remove LINSTOR runbooks;
- archive Cozystack bootstrap manifests;
- keep migration notes for rollback history.

## Rook/Ceph Risks

Rook/Ceph gives more freedom, but it is not automatically simpler.

Important risks:

- Ceph needs enough disk, memory, and network stability.
- A three-node cluster can run Ceph, but maintenance windows must be planned
  carefully because quorum and replica placement matter.
- Losing or wiping the wrong OSD device can destroy data.
- Rook/Ceph introduces Ceph-specific operational knowledge: monitors, managers,
  OSDs, pools, placement groups, CRUSH, recovery, scrubbing, and health states.
- Ceph replication traffic may contend with application traffic unless the
  storage network is planned.

Mitigations:

- use the 2.5Gbps private network for Ceph public/cluster traffic if possible;
- label OSD devices explicitly;
- keep Velero and off-cluster backups;
- test restore before moving critical data;
- document every StorageClass and pool.

## Repository Work Needed

Concrete repo changes to prepare for migration:

1. Add `home-server/gitops/storage/rook-ceph-poc/` as a future platform
   directory.
2. Add a Rook/Ceph runbook with PoC install, health checks, and cleanup.
3. Add a storage migration inventory listing every PVC and its owner.
4. Replace hardcoded `cozy.local` service references where possible.
5. Keep Argo CD workload Applications under the neutral `platform-apps-*`
   names instead of adding new Cozystack-specific names.
6. Split `tenant-root` workloads into dedicated namespaces. The first standard
   namespace for new normal app/ingress work is `apps`; new direct KubeVirt
   Kairos VMs default to the dedicated `vm` namespace.
7. Convert remaining non-Kairos VM workflows away from Cozystack `VMInstance`,
   or retire them. The old Cozystack VM creation workflows are retired; the
   remaining path is direct KubeVirt for Kairos VMs.
8. Add a `vanilla-k8s` bootstrap plan for plain Talos.

Current migration preparation files:

```text
home-server/bootstrap/plain-talos/
home-server/docs/inventory/cozystack-dependencies.md
home-server/gitops/storage/rook-ceph-poc/
home-server/gitops/virtualization/kubevirt-cdi-self-managed/
home-server/scripts/ceph-cutover-gate.sh
home-server/scripts/inventory-cozystack-dependencies.sh
home-server/scripts/storage-migration-status.sh
home-server/runbooks/kubevirt-cdi-self-managed.md
```

The current Rook/Ceph PoC HelmReleases are enabled and running against
LINSTOR-backed disposable OSD PVCs. They validate API/CSI behavior only. They
must not be promoted to the default storage layer or pointed at physical disks
until a restore-tested cutover plan exists.

Next concrete steps:

1. Decide whether the next Rook/Ceph test target is a parallel cluster, spare
   disk/partition, or disposable single-node lab.
2. Configure CDI scratch space to use a Ceph-backed StorageClass in that target
   environment, ideally as part of self-managed KubeVirt/CDI rather than a
   workload-level Argo CD Application.
3. Validate Garage on Ceph-backed PVCs.
4. Validate Velero restore into Ceph-backed PVCs.
5. Build a plain Talos bootstrap plan with explicit CNI, Rook/Ceph,
   KubeVirt/CDI, Traefik, Tailscale, Garage, and Argo CD/Flux boundaries.
6. Only after restore tests pass, plan the LINSTOR data migration and
   `r-linstor-data` wipe/reassignment.

Use `home-server/scripts/ceph-cutover-gate.sh` as the read-only production
cutover gate. The current cluster is expected to fail this gate because
`replicated` is still the default StorageClass, durable PVCs remain on LINSTOR,
CDI scratch still resolves to `replicated`, KubeVirt/CDI are still
Cozystack-owned, and `tenant-root`/Cozystack app resources still exist.

## Decision

The recommended direction is:

```text
Short term:
  keep current Cozystack cluster stable
  stop adding new Cozystack-specific abstractions
  make apps and VM manifests portable

Medium term:
  validate Rook/Ceph on disposable storage
  build a vanilla Talos Kubernetes target design
  migrate non-critical apps first

Long term:
  rebuild or replace the cluster as plain Talos Kubernetes
  use Rook/Ceph as primary replicated storage
  retire Cozystack, LINSTOR, and tenant-root assumptions
```

Do not start the destructive storage migration until backups and restore tests
have passed.
