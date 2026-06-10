# Database Branch Runbook

Run commands from `/home/kanadome/my-cozystack` through `nix develop -c`.

This runbook covers the first GitOps-managed database branch smoke flow. The
flow validates the user-facing APIs instead of applying raw CloudNativePG YAML:

```text
DatabaseInstance/app-main
  -> source schema seed Job
  -> DatabaseBranch/app-main-pr-1
  -> branch connection Secret
  -> preview check Job reads DATABASE_URL from the branch Secret
```

## GitOps Smoke

The smoke workload is tracked at
`home-server/gitops/workloads/databases/smoke/database-branch-smoke`.

Flux splits it into two ordered Kustomizations:

- `database-branch-smoke-source` applies `source/`, then waits for
  `DatabaseInstance/app-main` and `Job/app-main-source-schema`;
- `database-branch-smoke-preview` applies `preview/` only after the source
  phase is ready. The preview path is normally empty after the smoke branch is
  closed.

Flux manages it with:

```sh
nix develop -c flux -n flux-system get kustomization database-branch-smoke-source
nix develop -c flux -n flux-system get kustomization database-branch-smoke-preview
```

Expected high-level state:

```sh
nix develop -c kubectl -n database-branch-smoke get databaseinstance,dbbranch
nix develop -c kubectl -n database-branch-smoke get clusters.postgresql.cnpg.io
nix develop -c kubectl -n database-branch-smoke get job,pod,secret,pvc
```

Expected behavior while a preview manifest is present:

- `DatabaseInstance/app-main` becomes ready.
- source Secret `app-main-app` exposes the source connection `uri`.
- `Job/app-main-source-schema` creates table `branch_smoke_items` and one row
  in the source database.
- `DatabaseBranch/app-main-pr-1` creates a temporary CloudNativePG cluster.
- branch Secret `app-main-pr-1-pg-app` exposes the preview connection `uri`.
- `Job/app-main-pr-1-preview-check` reads that `uri` as `DATABASE_URL` and
  verifies `branch_smoke_items` exists with zero rows.
- after `ttl: 10m`, branch-generated cluster, Job, Pod, PVC, Secret, and
  Service resources are removed by the controller.

The source `DatabaseInstance` is intentionally durable for repeated smoke
checks. The branch is intentionally temporary and should be removed from
`preview/` after validation, just like a PR-close cleanup.

## Reconcile

Use Flux to apply the smoke resources:

```sh
nix develop -c flux -n flux-system reconcile source git flux-system
nix develop -c flux -n flux-system reconcile kustomization database-branch-smoke-source --with-source
nix develop -c flux -n flux-system reconcile kustomization database-branch-smoke-preview --with-source
```

Then wait for the source:

```sh
nix develop -c kubectl -n database-branch-smoke wait \
  databaseinstance/app-main \
  --for=condition=Ready \
  --timeout=20m
```

If the wait condition is unavailable, inspect the read model:

```sh
nix develop -c kubectl -n database-branch-smoke get databaseinstance app-main -o wide
```

## Preview Secret

Preview apps should not hard-code passwords or raw URLs. They should read the
branch connection Secret:

```yaml
env:
  - name: DATABASE_URL
    valueFrom:
      secretKeyRef:
        name: app-main-pr-1-pg-app
        key: uri
```

For pull requests, generate the branch request with:

```sh
nix develop -c home-server/scripts/ops/databasebranch-preview-gitops.sh create \
  --app-repo kanadomekei/example-app \
  --pr 123 \
  --ttl 72h
```

The helper writes `preview/app-main-pr-123.yaml` and updates
`preview/kustomization.yaml`. Commit that change manually, or use the
`DatabaseBranch Preview GitOps PR` GitHub Actions workflow to open the GitOps
PR automatically. That workflow calls the helper, validates the rendered
preview kustomization, commits the YAML change to an automation branch, and
opens a pull request.

The same workflow also accepts `repository_dispatch` events with type
`databasebranch-preview`, so application repositories can request a preview DB
without carrying the YAML generation logic themselves. The dispatch contract is
defined in `../design/databasebranch-preview-integration.md`.

The workflow is intentionally Git-only. It does not write directly to the
Kubernetes API.

After the preview is no longer needed, remove the `DatabaseBranch` manifest
from `preview/` and reconcile `database-branch-smoke-preview`. The helper can
prepare that cleanup change:

```sh
nix develop -c home-server/scripts/ops/databasebranch-preview-gitops.sh delete \
  --app-repo kanadomekei/example-app \
  --pr 123
```

Flux prune then deletes the `DatabaseBranch` object itself. TTL cleanup remains
a fallback that removes generated branch resources if PR-close cleanup is
missed.

## Migration Rule

Atlas is the migration verifier in the MVP.

- migration files live under `home-server/database/migrations/postgres`;
- GitHub Actions runs `home-server/scripts/ci/atlas-migrate-lint.sh`;
- `ATLAS_DEV_URL` points to a disposable PostgreSQL dev database;
- `DatabaseBranch` does not apply migrations itself;
- main DB migration execution is still manual or future `DatabaseMigration` /
  Bytebase work.

For preview environments, the first MVP rule is:

1. lint migrations in CI with Atlas;
2. create a schema-only branch from the current source DB;
3. run preview app checks against the branch Secret;
4. merge the generated GitOps PR so Flux creates or removes the branch;
5. apply reviewed migrations to the durable source DB through the chosen future
   migration workflow.

## Cleanup

Normal branch cleanup is PR-close GitOps deletion, with TTL expiry as the
fallback.

For manual cleanup:

```sh
nix develop -c kubectl -n database-branch-smoke delete dbbranch app-main-pr-1
```

Delete the branch before deleting the source database or namespace. Deleting
the namespace first can leave Crossplane/provider-kubernetes finalizers waiting
on resources in a terminating namespace.
