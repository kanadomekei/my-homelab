# Database Branch MVP

This note designs the first PlanetScale-like database branching MVP for this
home-cloud platform. The MVP is intentionally PostgreSQL-only and uses
CloudNativePG and Percona MySQL as database runtimes, Atlas for migration
linting, and a small platform controller for schema-only branch lifecycle and
TTL cleanup.

The goal is not to clone PlanetScale. The goal is to create a safe first
workflow for Git-like database development:

```text
main PostgreSQL database
  -> schema-only branch database
  -> Atlas migration lint
  -> preview app tests
  -> reviewed migration to main
  -> automatic branch cleanup
```

## Goals

- Create temporary PostgreSQL branch databases from a source database schema.
- Keep the first branch mode schema-only. Do not copy production data.
- Validate migrations with Atlas before they reach the main database.
- Expose branch connection details through Kubernetes Secrets.
- Delete expired branches automatically with TTL cleanup.
- Keep all user-facing resources GitOps-friendly.
- Leave room for Bytebase review, masked data branches, and multi-engine
  support later.

The multi-engine follow-up is tracked in `database-multi-engine.md`. That plan
keeps the current implementation as `postgres-cloudnativepg` and selects
Percona Operator for MySQL based on Percona Server for MySQL as the next
`mysql-percona` runtime candidate.

## Non-Goals

- No production data copy in the MVP.
- No masked data branch in the MVP.
- No storage-level copy-on-write branch in the MVP.
- No in-place merge of branch database state into the main database.
- No multi-engine support in the MVP.
- No Vitess, TiDB, CockroachDB, or YugabyteDB branch API yet.
- No Bytebase approval workflow in the first implementation.
- No automatic zero-downtime migration guarantee beyond what Atlas lint and the
  selected migration style can validate.

## Current Baseline

The cluster already has:

- CloudNativePG operator in `cnpg-system`;
- Percona Server for MySQL operator in `percona-mysql-system`;
- one smoke PostgreSQL cluster at `postgres-smoke/smoke-pg`;
- Ceph-backed `ceph-block` storage;
- GitOps through Flux;
- GitHub Actions validation;
- Vault and External Secrets for platform secrets;
- Harbor for platform images.

The MVP should build on this without changing the existing smoke cluster into a
production application database.

## Current Implementation State

Phase 1 and Phase 2 are implemented in Git:

- Atlas CLI is available from the Nix dev shell.
- GitHub Actions runs `home-server/scripts/ci/atlas-migrate-lint.sh`.
- migrations start in `home-server/database/migrations/postgres`.
- `DatabaseInstance` is a Crossplane-backed namespaced API under
  `home-server/gitops/platform/services/databases/databaseinstance`.

Phase 3 is partially implemented:

- the `DatabaseBranch` Go controller source exists under
  `home-server/controllers/database-branch`;
- the `DatabaseBranch` CRD, RBAC, and controller Deployment live under
  `home-server/gitops/platform/services/databases/database-branch`;
- the Deployment uses a digest-pinned Harbor image.

The first live schema-only branch smoke test passed on 2026-06-10:

- `DatabaseInstance/smoke-main` became ready;
- source DB had table `branch_smoke_items` and one source row;
- `DatabaseBranch/smoke-pr-2` created a temporary CloudNativePG cluster;
- schema-copy Job completed;
- branch DB had the table but `branch_row_count=0`;
- deleting the `DatabaseBranch` removed the branch cluster, Job, Pod, PVC,
  Secret, and Service selected by the branch label.
- `DatabaseBranch/ttl-pr-1` with `ttl: 3m` reached `Expired`, removed branch
  generated resources, and removed its finalizer after TTL expiry.

For smoke cleanup, delete the `DatabaseBranch` first, then the
`DatabaseInstance`, and only then delete the namespace. Deleting the namespace
first can strand Crossplane `Object` finalizers because provider-kubernetes
cannot create `ProviderConfigUsage` objects in a terminating namespace.

## High-Level Architecture

```text
GitHub PR
  -> GitHub Actions runs Atlas lint
  -> GitOps applies DatabaseBranch
  -> DatabaseBranch controller creates branch CloudNativePG Cluster
  -> schema-copy Job copies source schema into branch DB
  -> preview app uses branch connection Secret
  -> TTL cleanup deletes expired branch resources
```

Runtime resources:

```text
DatabaseInstance
  -> CloudNativePG Cluster
  -> primary Service
  -> app connection Secret

DatabaseBranch
  -> temporary CloudNativePG Cluster
  -> schema-copy Job
  -> branch connection Secret
  -> status endpoint / phase / expiresAt
```

The first GitOps-managed connection point is
`home-server/gitops/workloads/databases/smoke/database-branch-smoke`. It is split
into `source/` and `preview/` Flux Kustomizations so source schema seeding
finishes before branch creation starts. The `source/` path remains durable; the
`preview/` path is populated only while a branch preview is open:

```text
DatabaseInstance/app-main
  -> Job/app-main-source-schema
  -> temporary DatabaseBranch/app-main-pr-1
  -> temporary Secret/app-main-pr-1-pg-app
  -> temporary Job/app-main-pr-1-preview-check
```

This path validates the real user-facing flow: a durable database request is
applied by Flux, a temporary branch request is applied by Flux, the branch
controller creates the generated database resources, preview-style workloads
consume only the generated Secret, and PR-close cleanup removes the temporary
branch manifest from Git.

## Layering

Use the existing three-layer GitOps model:

```text
infrastructure/
  storage, networking, backup, security substrate

platform/
  services/databases/cloudnative-pg
  services/databases/databaseinstance
  services/databases/database-branch

workloads/
  databases/<app>/databaseinstance.yaml
  databases/<app>/branches/<branch>.yaml
```

Git should store desired resources such as `DatabaseInstance`,
`DatabaseBranch`, and migration files. Git should not store generated database
runtime Pods, PVCs, Services, schema-copy Jobs, or generated Secrets.

## API Model

### DatabaseInstance

`DatabaseInstance` represents a durable application database.

MVP scope:

- PostgreSQL with CloudNativePG;
- MySQL with Percona Server for MySQL Operator;
- one database and one owner user;
- small set of size presets;
- backup fields are reserved but not required for branch MVP.

Example:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: DatabaseInstance
metadata:
  name: app-main
  namespace: app-prod
spec:
  engine: postgres
  version: "17"
  size: small
  storage:
    size: 10Gi
    storageClass: ceph-block
  database:
    name: app
    owner: app
  backup:
    enabled: false
```

Initial fields:

| Field | Required | Meaning |
| --- | --- | --- |
| `engine` | yes | `postgres` or `mysql`. |
| `version` | yes | PostgreSQL `"17"` or MySQL `"8.4"`. |
| `size` | yes | Platform preset, initially `small`. |
| `storage.size` | yes | Root PostgreSQL data PVC size. |
| `storage.storageClass` | no | Defaults to `ceph-block`. |
| `database.name` | yes | Initial app database name. |
| `database.owner` | yes | Initial app owner role. |
| `backup.enabled` | no | Reserved for later production DB backup policy. |

Status fields:

| Field | Meaning |
| --- | --- |
| `phase` | High-level database phase. |
| `ready` | Whether the backing CloudNativePG cluster is ready. |
| `clusterName` | Backing CloudNativePG `Cluster`. |
| `rwServiceName` | Read-write service name. |
| `connectionSecretName` | Secret containing app connection details. |
| `databaseName` | Effective app database name. |
| `owner` | Effective owner role. |

### DatabaseBranch

`DatabaseBranch` represents a temporary schema-only branch database.

MVP scope:

- same-namespace source only;
- source must be a `DatabaseInstance`;
- branch mode is `SchemaOnly`;
- one CloudNativePG instance per branch;
- automatic cleanup by TTL;
- generated connection Secret in the same namespace.

Example:

```yaml
apiVersion: platform.kanadome.com/v1alpha1
kind: DatabaseBranch
metadata:
  name: app-pr-123
  namespace: app-prod
spec:
  sourceRef:
    name: app-main
  mode: SchemaOnly
  ttl: 72h
  database:
    name: app
    owner: app
```

Initial fields:

| Field | Required | Meaning |
| --- | --- | --- |
| `sourceRef.name` | yes | Same-namespace `DatabaseInstance` to branch from. |
| `mode` | yes | `SchemaOnly` only in the MVP. |
| `ttl` | yes | Lifetime such as `5m`, `24h`, `72h`, or `168h`. |
| `database.name` | no | Defaults to source database name. |
| `database.owner` | no | Defaults to source owner. |

Atlas settings are intentionally not part of `DatabaseBranch` in the MVP.
Migration linting belongs to CI, and future in-cluster migration execution
should use a separate `DatabaseMigration` API or Bytebase/Atlas workflow.

Status fields:

| Field | Meaning |
| --- | --- |
| `phase` | `Pending`, `Provisioning`, `CopyingSchema`, `Ready`, `Expired`, `Deleting`, or `Failed`. |
| `sourceDatabaseInstance` | Source `DatabaseInstance` name. |
| `clusterName` | Temporary CloudNativePG cluster name. |
| `rwServiceName` | Branch read-write service name. |
| `connectionSecretName` | Branch connection Secret. |
| `schemaCopyJobName` | Last schema-copy Job. |
| `expiresAt` | Computed expiration timestamp. |
| `observedTTL` | Effective TTL used by the controller. |
| `conditions` | `Ready` and `Expired` conditions for UI and automation. |

## Controller Choice

Use a small Go `controller-runtime` controller for `DatabaseBranch`.

Reason:

- branch creation is workflow-oriented;
- schema copy needs Jobs and readiness waits;
- TTL cleanup needs time-based reconciliation;
- status needs to reflect multiple child resources;
- future cleanup may need to call Bytebase or external systems.

`DatabaseInstance` can start as either:

- a Crossplane Composition that renders CloudNativePG `Cluster`; or
- a Go controller path shared with `DatabaseBranch`.

Recommended MVP:

- implement `DatabaseInstance` as a small Crossplane-backed API if the resource
  only renders CloudNativePG primitives;
- implement `DatabaseBranch` as a Go controller because it owns Jobs and TTL.

This keeps declarative provisioning and workflow reconciliation separate.

## Branch Creation Workflow

1. User or GitHub automation creates `DatabaseBranch`.
2. Controller validates:
   - `mode` is `SchemaOnly`;
   - source `DatabaseInstance` exists in the same namespace;
   - source status is ready;
   - source connection Secret exists;
   - TTL is within policy limits.
3. Controller creates a temporary CloudNativePG `Cluster`.
4. Controller waits for the branch cluster to become ready.
5. Controller creates a schema-copy Job.
6. Job runs `pg_dump --schema-only` against the source DB.
7. Job restores that schema into the branch DB with `psql`.
8. Controller verifies the Job succeeded.
9. Controller writes endpoint and Secret details into status.
10. Preview app or developer connects to the branch DB.

Schema-copy command shape:

```bash
pg_dump \
  --schema-only \
  --no-owner \
  --no-privileges \
  "${SOURCE_DATABASE_URL}" \
| psql "${TARGET_DATABASE_URL}"
```

The exact command should be wrapped in a platform-owned image so the Job does
not depend on arbitrary upstream images.

## Atlas Lint Workflow

Atlas lint should run in CI before a migration PR is merged.

Recommended first path:

```text
GitHub PR
  -> checkout repo
  -> start disposable PostgreSQL dev database
  -> atlas migrate lint with --dev-url
  -> fail PR if lint fails
```

Atlas `--dev-url` is a disposable validation database, not the branch database.
It is used so Atlas can replay migrations and inspect the resulting schema on a
real PostgreSQL engine.

MVP rule:

- `--dev-url` must point to an empty disposable PostgreSQL database;
- it must never point to production or a long-lived branch database;
- GitHub Actions is the first integration point;
- Atlas Operator or in-cluster Atlas Jobs can be added after the API model is
  stable.

Example command shape:

```bash
atlas migrate lint \
  --dir "file://migrations/postgres" \
  --dev-url "postgres://postgres:postgres@127.0.0.1:5432/postgres?sslmode=disable&search_path=public"
```

If branch preview needs to apply PR migrations into the branch DB, add a later
`DatabaseMigration` resource or a one-shot migration Job. Do not overload
`DatabaseBranch` with migration history.

## TTL Cleanup

TTL cleanup is a platform controller feature, not an Atlas feature.

`DatabaseBranch.spec.ttl` controls how long a branch can live:

```yaml
spec:
  ttl: 72h
```

The controller computes:

```text
expiresAt = creationTimestamp + ttl
```

When the branch expires, the controller:

1. sets `Expired=True`;
2. stops accepting new schema-copy or migration work for that branch;
3. deletes generated CloudNativePG `Cluster`;
4. deletes generated schema-copy Jobs;
5. deletes generated connection Secrets;
6. waits for child resources to disappear;
7. removes its finalizer from the `DatabaseBranch`.

MVP cleanup policy:

| Policy | MVP support | Meaning |
| --- | --- | --- |
| `Delete` | yes | Delete the branch DB and generated credentials when TTL expires. |
| `Retain` | no | Keep branch storage after expiration. Future escape hatch only. |
| `Suspend` | no | Stop compute but keep storage. Future optimization only. |

TTL policy limits:

| Item | Initial value |
| --- | --- |
| Minimum TTL | `1m` |
| Default TTL | `72h` |
| Maximum TTL | `168h` |

Branches that need to live longer should be recreated or promoted to a durable
`DatabaseInstance`. Long-lived branch DBs should not become hidden production
databases.

## Secrets And Access

Use Kubernetes Secrets as the integration point for apps.

Generated branch Secret should contain:

| Key | Meaning |
| --- | --- |
| `host` | Branch read-write service DNS name. |
| `port` | `5432`. |
| `database` | Branch database name. |
| `username` | Branch owner role. |
| `password` | Branch owner password. |
| `uri` | PostgreSQL connection URI. |

Rules:

- no inline passwords in `DatabaseBranch`;
- source and branch must be same namespace in the MVP;
- controller and schema-copy Job get only the RBAC needed for the target
  namespace;
- branch Secrets are deleted when the branch expires;
- production data credentials must not be copied to branch apps.

## Naming

Use deterministic generated names.

For `DatabaseBranch/app-pr-123`:

| Resource | Name |
| --- | --- |
| CloudNativePG Cluster | `app-pr-123-pg` |
| schema-copy Job | `app-pr-123-schema-copy` |
| connection Secret | `app-pr-123-pg-app` |
| read-write Service | `app-pr-123-pg-rw` |

Names must be truncated safely to Kubernetes DNS label limits and should include
a short hash if truncation is needed.

Required labels:

```yaml
platform.kanadome.com/databasebranch: app-pr-123
platform.kanadome.com/source-databaseinstance: app-main
platform.kanadome.com/temporary: "true"
```

## Failure Handling

Branch phases:

| Phase | Meaning |
| --- | --- |
| `Pending` | Request accepted, validation has not completed. |
| `Provisioning` | Branch CloudNativePG cluster is being created. |
| `CopyingSchema` | Schema-copy Job is running. |
| `Ready` | Branch DB is usable. |
| `Expired` | TTL has passed; cleanup is pending or in progress. |
| `Deleting` | Finalizer is deleting generated resources. |
| `Failed` | Validation, provisioning, or schema copy failed. |

Failure rules:

- failed schema copy should leave the branch cluster for inspection until TTL;
- operator can delete and recreate the `DatabaseBranch` for a clean retry;
- controller should set a clear `Failed` condition with the failing child
  resource name;
- cleanup should still work even when provisioning failed halfway.

## Safety Rules

- Branch mode is schema-only until data handling is explicitly designed.
- Source must be a ready `DatabaseInstance`.
- Source and branch must be in the same namespace for MVP.
- TTL is required.
- Generated branch credentials are not reused from source credentials.
- Atlas dev database must be disposable and empty.
- Main DB migration application is outside `DatabaseBranch`; use a future
  `DatabaseMigration` API or Bytebase/Atlas workflow.
- Direct SQL changes to production should be treated as drift and detected by
  Atlas.

## GitHub PR Flow

Recommended MVP user flow:

```text
1. Developer opens app PR.
2. CI runs Atlas lint against migrations.
3. Optional automation adds DatabaseBranch YAML for the PR.
4. Flux creates the branch DB.
5. Preview app consumes the branch Secret.
6. Developer validates app + migration against branch DB.
7. PR is reviewed and merged.
8. Branch TTL expires or PR-close automation deletes DatabaseBranch.
```

Manual branch creation is acceptable for the first smoke test. GitHub PR
automation can be added after the controller is stable.

The first Phase 5 bridge is a YAML generator plus a GitOps PR workflow, not a
direct cluster-writing GitHub Action:

```sh
nix develop -c home-server/scripts/ops/databasebranch-preview-gitops.sh create \
  --app-repo kanadomekei/example-app \
  --pr 123 \
  --ttl 72h
```

The wrapper calls `databasebranch-preview-yaml.sh`, writes the manifest into
the GitOps preview path, and updates `preview/kustomization.yaml`. The GitHub
Actions workflow `DatabaseBranch Preview GitOps PR` runs the same helper and
opens a pull request. It supports manual `workflow_dispatch` and app-side
`repository_dispatch` with event type `databasebranch-preview`. With
`sourceInstance: app-main` and `owner: app`, the preview connection Secret is
`app-main-pr-123-pg-app`. Preview app manifests should reference that Secret's
`uri` key as `DATABASE_URL`.

The app/platform integration contract is tracked separately in
`databasebranch-preview-integration.md`.

Keep the first PR automation GitOps-oriented:

1. create a branch-specific GitOps change containing `DatabaseBranch`;
2. run Atlas lint in CI;
3. merge the GitOps change when the PR preview should exist;
4. let Flux create the branch;
5. delete the `DatabaseBranch` on PR close, or rely on TTL as the fallback.
6. use the workflow `delete` action to open the GitOps cleanup PR.

Atlas remains a verifier, not the branch lifecycle engine:

- migration files live under `home-server/database/migrations/postgres`;
- CI runs `home-server/scripts/ci/atlas-migrate-lint.sh` against a disposable
  PostgreSQL dev database supplied by `ATLAS_DEV_URL`;
- `DatabaseBranch` copies the current source schema and does not apply pending
  migrations itself;
- applying reviewed migrations to the durable source DB belongs to a later
  `DatabaseMigration` API or Bytebase/Atlas workflow.

## Test Plan

### Static Validation

- validate CRD schemas;
- validate generated manifests with existing GitOps validation;
- run `git diff --check`;
- add Atlas lint to GitHub Actions for a sample migration directory.

### Smoke Test

1. Create a disposable `DatabaseInstance` in a test namespace.
2. Create one table in the source database through a migration.
3. Create `DatabaseBranch` with `mode: SchemaOnly` and short TTL.
4. Wait for branch `Ready=True`.
5. Connect to branch using generated Secret.
6. Verify the table schema exists.
7. Verify no source data rows were copied.
8. Wait for TTL or patch `ttl` to a short value.
9. Verify branch cluster, PVC, Job, and Secret are deleted.
10. Verify source database remains healthy.

### Failure Tests

- source `DatabaseInstance` missing;
- source not ready;
- invalid TTL;
- schema-copy Job fails;
- branch cluster fails to become ready;
- branch deleted while schema-copy Job is running;
- cleanup after partial provisioning.

## Implementation Phases

### Phase 0: Design And Repository Layout

- add this design note;
- decide platform paths;
- decide whether `DatabaseInstance` starts as Crossplane Composition or custom
  controller;
- add examples for the desired API shape.

### Phase 1: Atlas Lint In CI

- add Atlas to the dev shell if needed;
- add a sample migration directory;
- add GitHub Actions lint step using disposable PostgreSQL `--dev-url`;
- document that `--dev-url` is never a production DB.

Initial implementation path:

- Atlas CLI lives in the repository dev shell;
- migrations start in `home-server/database/migrations/postgres`;
- CI runs `home-server/scripts/ci/atlas-migrate-lint.sh`;
- GitHub Actions provides a disposable PostgreSQL service and passes it through
  `ATLAS_DEV_URL`.

### Phase 2: DatabaseInstance MVP

- create `DatabaseInstance` API;
- render CloudNativePG `Cluster`;
- expose connection Secret in status;
- smoke test one durable test database;
- keep backup disabled for MVP unless a separate backup design is ready.

Initial implementation path:

- `DatabaseInstance` is a Crossplane-backed namespaced API;
- the default Composition renders one CloudNativePG `Cluster`;
- the backing `Cluster` name matches the `DatabaseInstance` name;
- status reports CloudNativePG phase, readiness, read-write service, and
  generated app connection Secret name.

### Phase 3: DatabaseBranch Controller

- create `DatabaseBranch` CRD;
- implement validation and status;
- create branch runtime cluster;
- create schema-copy Job;
- generate branch connection Secret;
- implement finalizer and TTL cleanup.

Initial implementation path:

- `DatabaseBranch` is a native Kubernetes CRD, not a Crossplane XRD;
- the Go controller watches `platform.kanadome.com/v1alpha1 DatabaseBranch`;
- the controller creates a temporary CloudNativePG `Cluster` or
  `PerconaServerMySQL` depending on the source `DatabaseInstance`;
- PostgreSQL schema-copy reads `uri`; MySQL schema-copy reads normalized
  `host`, `database`, `username`, and `password` keys;
- TTL cleanup uses `creationTimestamp + spec.ttl`;
- GitOps installs CRD/RBAC and runs the controller with a digest-pinned Harbor
  image.

### Phase 4: End-To-End Branch Smoke

- create source DB;
- apply migration;
- create branch;
- verify schema-only copy;
- verify app connection Secret;
- verify TTL cleanup.

Initial verification:

- live schema-only creation/deletion smoke passed on 2026-06-10 with
  `smoke-pr-2`;
- branch deletion cleanup was verified for generated resources;
- live TTL expiry cleanup passed on 2026-06-10 with `ttl-pr-1`.
- GitOps-managed smoke resources are tracked under
  `gitops/workloads/databases/smoke/database-branch-smoke` and reconcile through
  `Kustomization/database-branch-smoke-source` and
  `Kustomization/database-branch-smoke-preview`.

### Phase 5: PR And Preview Integration

- associate branch names with PR numbers;
- optionally generate `DatabaseBranch` YAML from a portal or CLI;
- wire preview app to branch Secret;
- delete branch on PR close or let TTL expire.

Initial implementation path:

- `home-server/scripts/ops/databasebranch-preview-yaml.sh` generates PR
  preview `DatabaseBranch` YAML;
- `home-server/scripts/ops/databasebranch-preview-gitops.sh` manages the
  GitOps preview path for create/delete changes;
- `.github/workflows/databasebranch-preview-gitops-pr.yaml` opens the GitOps
  PR from either `workflow_dispatch` or `repository_dispatch` without writing
  to the Kubernetes API;
- examples live in `home-server/examples/database-branch`;
- preview apps consume the branch Secret's `uri` key as `DATABASE_URL`;
- direct GitHub Actions writes to Kubernetes are not part of the MVP.

## Future Extensions

After the MVP works:

- add Bytebase for review, approval, audit, and SQL policy;
- add `DatabaseMigration` as a separate API;
- add `Seed` and `MaskedSnapshot` branch modes;
- add restore-based branches from CloudNativePG backup artifacts;
- add PgBouncer through CloudNativePG `Pooler`;
- add per-namespace quotas and branch limits;
- add GitHub PR close cleanup automation;
- add portal UI for branch creation and status;
- evaluate Vitess, TiDB, CockroachDB, and YugabyteDB as separate engines.

## Open Questions

- Should `DatabaseInstance` be Crossplane-backed from day one, or should DB
  APIs share one Go controller?
- Should branch databases live in the source namespace or a dedicated preview
  namespace?
- Should branch schema be copied from the live source DB or reconstructed from
  the migration directory?
- Should Atlas migration application to a branch DB be a separate
  `DatabaseMigration` API in the MVP?
- Which source credential should schema-copy use: app owner, dedicated dump
  role, or a controller-managed role?
- Should expired `DatabaseBranch` objects be deleted automatically, or should
  they remain as status history after generated resources are cleaned?
