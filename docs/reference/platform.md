# Platform API

Crossplane provides the platform API layer for future self-service resources.
It is installed as a Flux-managed Helm release in `crossplane-system`.

## Current State

| Item | Value |
| --- | --- |
| Namespace | `crossplane-system` |
| Helm chart | `crossplane-stable/crossplane` |
| Chart version | `2.3.1` |
| App version | `2.3.1` |
| GitOps path | `platform/gitops/control-plane/crossplane/operator` |
| Metrics | enabled |

Crossplane packages are managed separately from the Helm release:

| Package | Version | Purpose |
| --- | --- | --- |
| `provider-kubernetes` | `v1.2.1` | Manage Kubernetes resources as Crossplane managed resources |
| `function-go-templating` | `v0.12.1` | Render composed resources from ComputeInstance templates |
| `function-auto-ready` | `v0.6.5` | Mark composite resources ready when composed resources are ready |

Package manifests are tracked in `platform/gitops/control-plane/crossplane/packages`.

## Platform GitOps Kustomizations

The platform layer is split by responsibility:

| Flux Kustomization | GitOps path | Purpose |
| --- | --- | --- |
| `crossplane-packages` | `platform/gitops/control-plane/crossplane/packages` | Crossplane provider and function packages |
| `compute-vm-catalog` | `platform/gitops/control-plane/services/compute/vm-catalog/standard` | Standard VM images and instance types |
| `computeinstance-service` | `platform/gitops/control-plane/services/compute/computeinstance` | ComputeInstance XRD, Composition, and ProviderConfig |
| `computeinstance-backup` | `platform/gitops/control-plane/services/compute/backup-automation` | ComputeInstance backup, schedule, and restore controllers |
| `databaseinstance-service` | `platform/gitops/control-plane/services/databases/databaseinstance` | DatabaseInstance XRD, Composition, and ProviderConfig |
| `database-branch-service` | `platform/gitops/control-plane/services/databases/database-branch` | DatabaseBranch CRD, RBAC, and controller Deployment |
| `percona-mysql-operator` | `platform/gitops/control-plane/services/databases/percona-mysql` | Percona Server for MySQL operator for the `mysql-percona` runtime |

Keep `platform/gitops/control-plane/crossplane` for engines and package
runtime, and `platform/gitops/control-plane/services` for capabilities exposed
to workloads. Concrete requests such as `ComputeInstance/debian-12-lan` stay
under `platform/gitops/resources`.

## ComputeInstance

`ComputeInstance` is the Crossplane-backed self-service VM API. It is a
namespaced Crossplane v2 composite resource, not a legacy v1 claim.

Next-phase design work for disk lifecycle status, backup/restore APIs, catalog
growth, and UI integration is tracked in
`../design/computeinstance-next-phase.md`.

| Item | Value |
| --- | --- |
| API | `platform.kanadome.com/v1alpha1` |
| Kind | `ComputeInstance` |
| XRD | `computeinstances.platform.kanadome.com` |
| Composition | `standard-computeinstance` |
| GitOps path | `platform/gitops/control-plane/services/compute/computeinstance` |
| Flux Kustomization | `computeinstance-service` |
| ProviderConfig | `ClusterProviderConfig/in-cluster` |

The MVP supports standard KubeVirt VMs from the VM catalog:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstance
metadata:
  name: debian-dev
  namespace: vm-workloads
spec:
  image: debian-12
  size: small
  storage:
    root: 16Gi
    deletionPolicy: Delete
  access:
    ssh:
      username: kanadome
      publicKeySecretRef:
        name: kanadome-ssh-public-key
    lan:
      enabled: true
      ipMode: Auto
  power: Running
  backup:
    enabled: false
    schedule: manual
    retention: 168h
```

The Composition creates:

- a cloud-init `Secret`;
- a CDI `DataVolume` for generated root disks;
- a KubeVirt `VirtualMachine`;
- an SSH `Service/type: LoadBalancer` using Cilium L2.

The SSH public key Secret must exist in the same namespace as the
`ComputeInstance`.
The Composition reads that public key through Crossplane `ExtraResources` and
renders it into the generated cloud-init user data. This is intentionally used
instead of KubeVirt `accessCredentials.noCloud` for the MVP because validation
showed that explicit cloud-init rendering works reliably for a custom username
on the Debian 12 genericcloud image.

Supported catalog images:

| Image | Catalog DataSource |
| --- | --- |
| `debian-12` | `vm-images/debian-12-genericcloud-amd64` |
| `ubuntu-24.04` | `vm-images/ubuntu-24-04-noble-cloudimg-amd64` |
| `fedora-44` | `vm-images/fedora-44-cloud-base-amd64` |
| `nixos-26.05` | `vm-images/nixos-26-05-cloudinit-amd64` |

The NixOS catalog image is generated from
`scripts/build/nixos-26-05-computeinstance.nix` with
`nixos-generators -f kubevirt` and uploaded to CDI. It is not fetched from a
public HTTP qcow2 URL.

For normal new VMs, omit `storage.existingRootPVC` and set `storage.root`.
Crossplane then creates a new CDI `DataVolume` and root PVC from the selected
catalog image. Choose the disk behavior explicitly:

| User intent | API fields | Delete behavior | Status readback |
| --- | --- |
| Delete disk with VM | `storage.root`, `deletionPolicy: Delete` | Deletes the generated `DataVolume` and root PVC when the `ComputeInstance` is deleted. | `rootDiskSource=Generated`, `rootDiskManaged=true`, `rootDiskRetainedOnDelete=false` |
| Keep disk after VM deletion | `storage.root`, `deletionPolicy: Retain` | Leaves the generated `DataVolume` and root PVC behind when the `ComputeInstance` is deleted. | `rootDiskSource=Generated`, `rootDiskManaged=true`, `rootDiskRetainedOnDelete=true` |
| Use existing disk | `storage.existingRootPVC` | Always retains the referenced PVC because it was not created by this `ComputeInstance`. | `rootDiskSource=ExistingPVC`, `rootDiskManaged=false`, `rootDiskRetainedOnDelete=true` |

These disk lifecycle modes were verified against the live cluster on 2026-06-09
with disposable Debian 12 ComputeInstances for `Delete`, `Retain`, and
`existingRootPVC`.

For a controlled migration or recovery, `storage.existingRootPVC` can point at
an existing PVC in the same namespace:

```yaml
spec:
  storage:
    existingRootPVC: debian-12-lan-root
    deletionPolicy: Retain
```

When `existingRootPVC` is set, the Composition does not create a
root `DataVolume`. It attaches the named PVC through KubeVirt
`persistentVolumeClaim` instead, and the effective disk policy is always
`Retain`. The referenced PVC must already exist, be a bootable VM disk, and be
safe to attach to the new VM.

`spec.backup` records the ComputeInstance backup policy:

| Field | Meaning |
| --- | --- |
| `enabled` | Marks the VM for ComputeInstance-level backup operations. |
| `schedule` | Logical cadence: `manual`, `daily`, `weekly`, or `monthly`. |
| `retention` | Velero TTL to use for on-demand backups: `24h`, `168h`, `672h`, or `2160h`. |

The MVP does not create Velero `Schedule` resources automatically. The policy
is surfaced in status and labels so runbooks or future automation can select
the VM resources and create Velero CSI snapshot backups consistently.
Generated VM resources carry `platform.kanadome.com/computeinstance`,
`platform.kanadome.com/backup-enabled`,
`platform.kanadome.com/backup-schedule`, and
`platform.kanadome.com/backup-retention` labels.

The legacy scheduled automation path is a CronJob MVP that lists opted-in
`ComputeInstance` resources by namespace allow-list and invokes the
ComputeInstance backup helper per VM. `manual` remains manual-only, while
`daily`, `weekly`, and `monthly` are selected by matching CronJobs. The
API-managed path uses `ComputeInstanceBackupSchedule` to create one CronJob per
target and cadence; each run creates a one-shot `ComputeInstanceBackup`.

The API path now has small controller MVPs. `ComputeInstanceBackup` represents
one stopped-snapshot backup request and can either require the VM to already be
stopped, stop/restart it during an explicit backup run, or take a
crash-consistent online CSI snapshot with `mode: OnlineSnapshot` and
`powerPolicy: SnapshotOnly`. `ComputeInstanceRestore` represents one safe
restore into a separate namespace with a stopped VM. Keep
production restore flows away from in-place root PVC replacement. The
controllers create short-lived Jobs or CronJobs and own status and safety
checks. Backup status carries the
minimal source VM read model needed by restore, and restore brings back only
the root PVC, CSI snapshot metadata, and SSH public key Secret before creating
a stopped `ComputeInstance`. Temporal is the preferred future workflow engine
after the simple path proves the API model.

`ComputeInstance.status` is the UI/API read model for the MVP:

| Field | Meaning |
| --- | --- |
| `phase` | KubeVirt printable VM status. |
| `rootPVC` | Root disk PVC name used by the generated VM. |
| `diskDeletionPolicy` | Effective generated disk policy: `Delete` or `Retain`. Existing root PVCs report `Retain`. |
| `rootDiskSource` | `Generated` when Crossplane creates the root disk from the image catalog, or `ExistingPVC` when `storage.existingRootPVC` is used. |
| `rootDiskManaged` | Whether the root disk was created by this `ComputeInstance`. |
| `rootDiskRetainedOnDelete` | Whether deleting the `ComputeInstance` leaves the root disk behind. |
| `vmReady` | Generated KubeVirt VM reports `status.ready=true`. |
| `sshReady` | LAN SSH Service has a LoadBalancer IP. This does not prove guest SSH login. |
| `restartRequired` | KubeVirt reports that a non-live-updatable VM template field changed and a planned restart is needed. |
| `lanIP` | Cilium L2 LoadBalancer IP for SSH when LAN access is enabled. |
| `sshCommand` | Convenience SSH command when `lanIP` is assigned. |
| `backupEnabled` | Effective `spec.backup.enabled`. |
| `backupSchedule` | Effective `spec.backup.schedule`. |
| `backupRetention` | Effective `spec.backup.retention`. |

MVP limits:

- `image`: `debian-12`, `ubuntu-24.04`, `fedora-44`, or `nixos-26.05`;
- `size`: `small`, `medium`, or `large`;
- new root disk: `16Gi-100Gi` on `ceph-block`, or an existing same-namespace
  root PVC through `storage.existingRootPVC`;
- root disk deletion policy: `Delete` or `Retain` for generated root disks;
- LAN IP: auto-assigned from the Cilium `vm-lan` pool;
- SSH key: `SecretRef` only, no inline public keys;
- backup policy is metadata and runbook driven, not an automatic scheduler yet;
- no arbitrary cloud-init passthrough;
- no Kairos, App VM, GPU, multiple NIC, or multiple disk support yet.

Examples are in `examples/computeinstance`.

The older VM request API has been removed. Persistent VM workloads should use
`ComputeInstance` only. The shared provider-kubernetes
`ClusterProviderConfig` is owned by the ComputeInstance API path.

The first UI should create and update only `ComputeInstance` resources. It
should not expose raw KubeVirt VM YAML. Keep the initial UI form aligned to
these stable inputs: `metadata.name`, namespace, `image`, `size`,
`storage.root` or `storage.existingRootPVC`, `storage.deletionPolicy`,
`access.ssh.username`, `access.ssh.publicKeySecretRef.name`,
`access.lan.enabled`, `power`, and `backup`.

For production use, the first portal should create GitHub pull requests that
change GitOps YAML. Direct Kubernetes API writes should be reserved for
disposable development namespaces with quota, admission, and cleanup policies.

## DatabaseInstance

`DatabaseInstance` is the Crossplane-backed durable database API. It hides
runtime-specific operator YAML behind a smaller namespaced platform resource.

| Item | Value |
| --- | --- |
| API | `platform.kanadome.com/v1alpha1` |
| Kind | `DatabaseInstance` |
| XRD | `databaseinstances.platform.kanadome.com` |
| Composition | `cloudnativepg-databaseinstance` |
| GitOps path | `platform/gitops/control-plane/services/databases/databaseinstance` |
| Flux Kustomization | `databaseinstance-service` |
| ProviderConfig | `ClusterProviderConfig/database-in-cluster` |

The Composition name is a legacy compatibility name. Its template now selects
either CloudNativePG or Percona MySQL based on `spec.engine` and
`spec.runtime`.

The API currently supports:

| Engine | Runtime | Version | Backing resource | Branch support |
| --- | --- | --- | --- | --- |
| `postgres` | `postgres-cloudnativepg` | `17` | CloudNativePG `Cluster` | yes |
| `mysql` | `mysql-percona` | `8.4` | Percona `PerconaServerMySQL` | no |

PostgreSQL exposes CloudNativePG readiness, service names, database name,
owner, and application connection Secret name in status. MySQL is intentionally
limited to `instances: 1` in the first MVP. It exposes the Percona HAProxy
Service name in status and creates a normalized application Secret named
`<instance>-<owner>` with `host`, `port`, `database`, `username`, `password`,
and `uri`. A generated bootstrap Job creates the requested MySQL database and
owner user before `status.ready` becomes true. For now, `DatabaseBranch`
should only target PostgreSQL `DatabaseInstance` resources.

The first GitOps-managed smoke workload lives at
`platform/gitops/resources/databases/smoke/database-branch-smoke`. Flux applies
`database-branch-smoke-source` first to request `DatabaseInstance/app-main` and
seed a small source schema. The `database-branch-smoke-preview` Kustomization is
the PR-like preview slot: add a temporary `DatabaseBranch` manifest there while
a preview is open, then remove it so Flux prunes the branch object. During the
validated smoke run, a preview-style Job read the branch Secret's `uri` key as
`DATABASE_URL`.

## DatabaseBranch

`DatabaseBranch` is the schema-only temporary database branch API for PR and
preview workflows. It is implemented as a native Kubernetes CRD plus a small Go
controller because the branch lifecycle includes readiness waits, a schema-copy
Job, status updates, finalizers, and TTL cleanup.

| Item | Value |
| --- | --- |
| API | `platform.kanadome.com/v1alpha1` |
| Kind | `DatabaseBranch` |
| CRD | `databasebranches.platform.kanadome.com` |
| Controller source | `controllers/database-branch` |
| GitOps path | `platform/gitops/control-plane/services/databases/database-branch` |
| Flux Kustomization | `database-branch-service` |

Current implementation state:

- CRD, RBAC, and controller Deployment are tracked in GitOps.
- The Deployment uses a digest-pinned image from
  `harbor.lan.kanadome.com/platform/database-branch-controller`.
- `spec.sourceRef.name` points to a same-namespace `DatabaseInstance`.
- `spec.mode` is `SchemaOnly` only.
- `spec.ttl` defaults to `72h` and is capped by the controller between `1m`
  and `168h`.
- The controller creates a temporary CloudNativePG `Cluster`, waits for it to
  become ready, runs a `pg_dump --schema-only | psql` Job, and removes
  generated resources when TTL expires or the branch is deleted.
- A live schema-only smoke test passed on 2026-06-10: the branch DB contained
  the copied table schema and zero source rows, and deleting the
  `DatabaseBranch` removed branch-generated resources.
- A live TTL smoke test passed on 2026-06-10: `ttl: 3m` moved the branch to
  `Expired`, removed branch-generated resources, and removed the branch
  finalizer.

Generate a PR preview branch manifest with:

```sh
nix develop -c scripts/ops/databasebranch-preview-gitops.sh create \
  --app-repo kanadomekei/example-app \
  --pr 123
```

Preview app examples are in `examples/database-branch`. The app
should read `DATABASE_URL` from the generated branch Secret's `uri` key.
For GitHub-driven operation, use the `DatabaseBranch Preview GitOps PR`
workflow. It creates or removes the preview manifest in Git and opens a PR;
Flux applies the result after merge. Application repositories should call the
platform workflow through `repository_dispatch` instead of carrying their own
DatabaseBranch YAML generation logic.

Atlas is used for migration linting and validation, not for creating
`DatabaseBranch` resources. Future in-cluster migration execution should be a
separate API or Bytebase/Atlas workflow.

Operational rules for the MVP:

- commit desired `DatabaseInstance` and `DatabaseBranch` resources under
  `platform/gitops/resources`, not under `platform/gitops/control-plane`;
- do not commit generated CloudNativePG clusters, Pods, PVCs, Services, Jobs,
  or generated connection Secrets;
- keep branch mode `SchemaOnly` until masked or data-bearing branch modes are
  designed;
- preview workloads read the generated branch Secret's `uri` key as
  `DATABASE_URL`;
- GitHub Actions should generate or validate GitOps YAML and open PRs; it
  should not directly write production preview resources to the Kubernetes API.

See `../runbooks/database-branch.md` for the smoke procedure.

## Percona MySQL

Percona Operator for MySQL based on Percona Server for MySQL is installed as
the selected MySQL runtime for `DatabaseInstance(engine: mysql,
runtime: mysql-percona)`.

| Item | Value |
| --- | --- |
| Runtime name | `mysql-percona` |
| Namespace | `percona-mysql-system` |
| Helm chart | `percona/ps-operator` |
| Chart version | `1.1.0` |
| GitOps path | `platform/gitops/control-plane/services/databases/percona-mysql` |
| Flux Kustomization | `percona-mysql-operator` |

The Helm release runs with `watchAllNamespaces: true` so the operator can
reconcile `PerconaServerMySQL` resources generated by workload-namespace
`DatabaseInstance` objects.

`DatabaseBranch` still supports only `postgres-cloudnativepg`. Future work
should add a normalized MySQL connection Secret, then a `mysql-percona`
DatabaseBranch adapter or a future `DatabaseClass`.

See `../design/database-multi-engine.md` for the staged multi-engine plan.

The first smoke workload is tracked separately under
`platform/gitops/resources/databases/smoke/percona-mysql-smoke`. It creates a small
single-node `PerconaServerMySQL/mysql-smoke` in `percona-mysql-system`. This
smoke shape uses unsafe single-node flags and is not a production MySQL
topology. The smoke
manifest keeps the disabled `backup.pitr.enabled: false` block explicit because
the 1.1.0 operator status reconciler reads that field even when backups are not
used. The MySQL container uses a `4Gi` memory limit because the first 1Gi smoke
attempt was OOMKilled during InnoDB Cluster bootstrap.

## Crossview

Crossview provides a dashboard for Crossplane resources.

| Item | Value |
| --- | --- |
| Namespace | `crossview` |
| Helm chart | `crossview/crossview` |
| Chart version | `4.4.0` |
| App version | `v4.4.0` |
| GitOps path | `platform/gitops/control-plane/ui/crossview` |
| URL | `https://crossview.kanadome.com` |
| Origin service | `http://crossview-service.crossview.svc.cluster.local:80` |

Crossview credentials are stored in Vault at
`secret/data/crossview/config` and materialized by External Secrets Operator as
`crossview/crossview-secrets`.

Required Vault keys:

- `admin-username`
- `admin-password`
- `db-password`
- `session-secret`

Crossview should remain protected by Cloudflare Access because it exposes
cluster and Crossplane operational state.

## CloudNativePG

CloudNativePG provides the PostgreSQL operator layer for future database
self-service APIs.

| Item | Value |
| --- | --- |
| Namespace | `cnpg-system` |
| Helm chart | `cnpg/cloudnative-pg` |
| Chart version | `0.28.2` |
| App version | `1.29.1` |
| GitOps path | `platform/gitops/control-plane/services/databases/cloudnative-pg` |
| Scope | cluster-wide |
| PodMonitor | enabled |
| Grafana dashboard | installed in `monitoring` |

No application PostgreSQL clusters are created by this operator install. Create
database clusters only after the backup, secret, and ownership model for the
target application is defined.

The first database self-service direction is tracked in
`../design/database-branch-mvp.md`. It starts with CloudNativePG,
schema-only `DatabaseBranch`, Atlas lint, and TTL cleanup before adding
Bytebase approval or data-bearing branch modes.

## PostgreSQL Smoke Cluster

A small CloudNativePG cluster validates the operator and Ceph-backed PostgreSQL
storage path.

| Item | Value |
| --- | --- |
| Namespace | `postgres-smoke` |
| Cluster | `smoke-pg` |
| Instances | `1` |
| PostgreSQL image | `ghcr.io/cloudnative-pg/postgresql:17` |
| Storage | `1Gi` on `ceph-block` |
| Database | `app` |
| Owner | `app` |
| GitOps path | `platform/gitops/resources/databases/smoke/postgres-smoke` |

This is a smoke-test database, not a production application database. It has no
scheduled backup policy yet.

## Harbor

Harbor provides the internal container registry for platform-owned images,
including future controller and build output images.

| Item | Value |
| --- | --- |
| Namespace | `harbor` |
| Helm chart | `harbor/harbor` |
| Chart version | `1.19.0` |
| App version | `v2.15.0` |
| GitOps path | `platform/gitops/control-plane/services/registry/harbor` |
| Exposure | LAN-only Cilium `LoadBalancer` |
| URL | `https://harbor.lan.kanadome.com` |
| LAN IP | `192.168.11.230` |
| TLS | cert-manager `Certificate/harbor-tls`, Let's Encrypt DNS-01 |
| Storage | registry `20Gi`, database `5Gi`, redis `1Gi`, job logs `1Gi` on `ceph-block` |
| Trivy scanner | disabled for the first install |

Harbor credentials and internal shared secrets are stored in Vault at
`secret/data/harbor/config` and materialized by External Secrets Operator as
`harbor/harbor-secrets`.
Harbor automation credentials are separate from the admin account. The
`robot$platform-publisher` robot account is stored at
`secret/data/harbor/robot/platform-publisher` and materialized as
`harbor/harbor-robot-platform-publisher`.

Harbor project naming:

| Project | Purpose |
| --- | --- |
| `platform` | Platform-owned controller and helper images. |
| `apps` | Future app build output images. |
| `vm-images` | VM boot artifacts and bootable-container experiments. |

Image references in GitOps should be digest-pinned. Build helpers may publish
Git SHA tags, but deployment manifests should not consume `latest`. Retention
should keep digest-pinned rollback targets, delete old smoke/CI tags once they
are no longer referenced, and preserve `vm-images` artifacts until restore
testing exists for the related VM path.

Harbor is intentionally not public. `harbor.lan.kanadome.com` resolves to a
private LAN IP and should be reachable only from the local network. DNS-01 is
used so the certificate can be issued without exposing HTTP from the cluster.
Before using Harbor from Talos nodes, KubeVirt guests, or CI, verify container
runtime trust, robot account credentials, and namespace pull secret policy.

## vCluster Platform

vCluster Platform provides the UI and management plane for creating and
operating virtual Kubernetes clusters.

| Item | Value |
| --- | --- |
| Namespace | `vcluster-platform` |
| Helm chart | `loft/vcluster-platform` |
| Chart version | `4.9.1` |
| GitOps path | `platform/gitops/control-plane/services/virtual-clusters/vcluster-platform` |
| URL | `https://vcluster.kanadome.com` |
| Origin service | `http://loft.vcluster-platform.svc.cluster.local:80` |
| Storage | `10Gi` on `ceph-block` |
| Cost control | disabled |

The admin password is stored in Vault at
`secret/data/vcluster-platform/admin`, materialized by External Secrets
Operator as `vcluster-platform/vcluster-platform-admin`, and injected into the
Helm release with `valuesFrom`.

vCluster Platform should remain protected by Cloudflare Access because it can
create and manage tenant-like Kubernetes environments.

The built-in cost control dashboard is disabled. It otherwise provisions
Platform-managed Prometheus instances with large persistent volumes, while this
cluster already runs kube-prometheus-stack.

## Development vCluster

A small OSS vCluster instance validates the virtual cluster path before adding
self-service templates.

| Item | Value |
| --- | --- |
| Namespace | `vcluster-dev` |
| Helm chart | `loft/vcluster` |
| Chart version | `0.34.1` |
| Release | `dev-vcluster` |
| GitOps path | `platform/gitops/resources/virtual-clusters/dev/dev-vcluster` |
| Storage | `5Gi` on `ceph-block` |

This virtual cluster is for platform validation and development workflows. Do
not treat it as a production tenant until backup, quota, network policy, and
identity boundaries are defined.

## Kratix

Kratix provides a framework for building self-service platform APIs as
Promises. It is installed as a GitOps-managed upstream release manifest.

| Item | Value |
| --- | --- |
| Namespace | `kratix-platform-system` |
| Release | `latest` |
| Manifest digest | `sha256:4365eae6d6b93367cfbef7324b5f4b6663a1b22c69265bf3fa216307e2d2ef7a` |
| GitOps path | `platform/gitops/control-plane/kratix` |
| Controller | `kratix-platform-controller-manager` |
| Certificate dependency | `cert-manager` |

No Promises, Destinations, or StateStores are installed yet. The first useful
Promise should model a narrow service, such as a PostgreSQL request backed by
CloudNativePG or an app environment backed by Knative.

## Intended Use

Crossplane should be used to define higher-level platform resources, such as:

- application PostgreSQL instances;
- VM request abstractions backed by KubeVirt;
- application environments that combine namespace, database, secrets,
  monitoring, backup labels, and public access configuration.

Flux remains the source-of-truth reconciler. The expected flow is:

```text
Git
  -> Flux applies Crossplane Composite Resources
    -> Crossplane expands them into concrete Kubernetes resources
```

## Design Rules

- Start with one narrow Composition before building a broad platform API.
- Prefer GitOps-managed Claims over ad-hoc `kubectl apply`.
- Keep Provider credentials in Vault and materialize them with External Secrets.
- Do not let Crossplane manage Flux bootstrap, Vault bootstrap, or other
  resources that Crossplane itself depends on.
- Keep generated user-facing APIs small: use sizes such as `small`, `medium`,
  and `large` rather than exposing every backend field.

## Next Candidates

- Keep the first GitOps-managed persistent VM,
  `vm-workloads/debian-12-lan`, stable under normal Flux pruning.
- Add a Kratix Promise or UI workflow that creates a `ComputeInstance`.
- Add a PostgreSQL Composition backed by CloudNativePG once the backup model is
  settled for application databases.
