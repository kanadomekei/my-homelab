# Repository Layout Migration

This note defines the planned repository reorganization from the current
`home-server/`-centered layout to a platform-oriented monorepo layout.

The migration should be done in one coordinated change, not in small path
drifts. That keeps the repository from living in two layouts for a long time,
but it requires careful validation because Flux paths, scripts, tests, and docs
will all move together.

## Goals

- Stop using `home-server/` as the root for every concern.
- Make the repository read as a developer platform monorepo.
- Reserve clear locations for the future Go Platform API and SvelteKit portal.
- Avoid `platform/gitops/platform` path duplication.
- Rename GitOps `workloads` to `resources`.
- Keep the three GitOps responsibilities clear:
  - infrastructure substrate;
  - platform control plane;
  - concrete resources.

## Target Layout

```text
my-cozystack/
  platform/
    api/
    portal/
    controllers/
    gitops/
      clusters/
      infrastructure/
      control-plane/
      resources/

  docs/
  scripts/
  tests/
  nix/
  bootstrap/
  database/
  examples/
```

## Directory Meaning

| Path | Meaning |
| --- | --- |
| `platform/api` | Future Go Platform API. |
| `platform/portal` | Future SvelteKit portal. |
| `platform/controllers` | Kubernetes custom controllers owned by this platform. |
| `platform/gitops/clusters` | Flux entrypoints and cluster definitions. |
| `platform/gitops/infrastructure` | Cluster substrate: networking, storage, security, backup, observability, virtualization, serverless foundations. |
| `platform/gitops/control-plane` | Platform control plane: Crossplane, platform APIs, catalogs, database operators, registry, platform UIs. |
| `platform/gitops/resources` | Concrete VM, DB, app, virtual-cluster, smoke, and production resource requests. |
| `docs` | Architecture, design, reference, decisions, and runbooks. |
| `scripts` | CI, operational, build, smoke, and developer scripts. |
| `tests` | Repository policy and future smoke tests. |
| `nix` | Nix helper modules, package definitions, and image-related inputs. |
| `bootstrap` | Cluster bootstrap, reinstall, PXE, and disaster-recovery inputs. |
| `database` | Repository-level database migration inputs that are validated by CI. |
| `examples` | User-facing examples and sample resource requests. |

## Current To Target Mapping

```text
home-server/clusters
  -> platform/gitops/clusters

home-server/gitops/infrastructure
  -> platform/gitops/infrastructure

home-server/gitops/platform
  -> platform/gitops/control-plane

home-server/gitops/workloads
  -> platform/gitops/resources

home-server/controllers
  -> platform/controllers

home-server/docs
  -> docs

home-server/scripts
  -> scripts

home-server/tests
  -> tests

home-server/bootstrap
  -> bootstrap

home-server/database
  -> database

home-server/examples
  -> examples
```

New directories:

```text
platform/api
platform/portal
nix
```

The first migration may create `platform/api`, `platform/portal`, and `nix` as scaffold
directories only. They do not need full implementations as part of the layout
move.

## GitOps Layer Rename

The current GitOps layers are:

```text
gitops/
  infrastructure/
  platform/
  workloads/
```

The target GitOps layers are:

```text
platform/gitops/
  infrastructure/
  control-plane/
  resources/
```

Mapping:

| Current | Target | Reason |
| --- | --- | --- |
| `infrastructure` | `infrastructure` | Name remains accurate for cluster substrate. |
| `platform` | `control-plane` | Avoids `platform/gitops/platform` and better describes platform operators, APIs, catalogs, and UIs. |
| `workloads` | `resources` | Better describes concrete platform-created VM, DB, app, and virtual-cluster resources. |

## Flux Path Migration

Flux currently reconciles paths under:

```text
home-server/clusters/plain-talos
home-server/gitops/...
```

After the migration, Flux paths should point to:

```text
platform/gitops/clusters/plain-talos
platform/gitops/infrastructure/...
platform/gitops/control-plane/...
platform/gitops/resources/...
```

All `Kustomization.spec.path` values must be updated in the same commit as the
directory move. Existing Flux `Kustomization.metadata.name` values should remain
stable unless a name is actively misleading. Path changes alone should be
preferred to avoid unnecessary operational churn.

Expected examples:

```text
./home-server/gitops/platform/services/databases/database-branch
  -> ./platform/gitops/control-plane/services/databases/database-branch

./home-server/gitops/workloads/databases/smoke/database-branch-smoke/source
  -> ./platform/gitops/resources/databases/smoke/database-branch-smoke/source

./home-server/gitops/workloads/vms/production
  -> ./platform/gitops/resources/vms/production
```

## Reference Updates

The migration must update repository-local references in:

- docs;
- scripts;
- tests;
- GitHub Actions workflows;
- Flux `Kustomization` manifests;
- kustomization resources;
- README files;
- runbooks;
- build and publish scripts.

Common path substitutions:

```text
home-server/docs
  -> docs

home-server/scripts
  -> scripts

home-server/tests
  -> tests

home-server/controllers
  -> platform/controllers

home-server/gitops/platform
  -> platform/gitops/control-plane

home-server/gitops/workloads
  -> platform/gitops/resources

home-server/gitops/infrastructure
  -> platform/gitops/infrastructure

home-server/clusters
  -> platform/gitops/clusters

home-server/bootstrap
  -> bootstrap

home-server/database
  -> database

home-server/examples
  -> examples
```

## Pre-Migration Inventory

The initial inventory found 371 tracked files under `.github/` and
`home-server/`.

Current first-level directories under `home-server/`:

```text
bootstrap
clusters
controllers
database
docs
examples
gitops
scripts
tests
```

Important reference categories that must be updated in the one-shot migration:

| Category | Examples |
| --- | --- |
| Nix shell path setup | `flake.nix` exports `home-server/scripts` into `PATH`. |
| GitHub Actions | `.github/workflows/gitops-validate.yaml`, `.github/workflows/databasebranch-preview-gitops-pr.yaml`. |
| Flux root | `home-server/clusters/plain-talos/flux-system/gotk-sync.yaml`. |
| Flux child paths | `home-server/gitops/**/flux-kustomizations.yaml`. |
| Cluster kustomization | `home-server/clusters/plain-talos/kustomization.yaml` references `../../gitops/...`. |
| Policy tests | `home-server/tests/policy/*.py` hard-code old GitOps and script paths. |
| CI scripts | `home-server/scripts/ci/gitops-preflight.sh` renders old paths and runs old test paths. |
| Build scripts | controller image publish scripts point at `home-server/controllers/...`. |
| Go modules | controller module paths and imports include `home-server/controllers/...`. |
| Docs and runbooks | many command examples use `home-server/...` paths. |
| Bootstrap helpers | PXE and Talos helper scripts reference `home-server/bootstrap/...`. |
| Atlas migrations | migration lint defaults to `home-server/database/migrations/postgres`. |

Direct Flux path examples discovered during inventory:

```text
./home-server/clusters/plain-talos
./home-server/gitops/infrastructure/serverless/knative-serving/crds
./home-server/gitops/infrastructure/serverless/knative-serving/core
./home-server/gitops/infrastructure/serverless/kourier
./home-server/gitops/infrastructure/virtualization/cdi/operator
./home-server/gitops/infrastructure/virtualization/cdi/instance
./home-server/gitops/infrastructure/virtualization/kubevirt/operator
./home-server/gitops/infrastructure/virtualization/kubevirt/instance
./home-server/gitops/platform/control-plane/crossplane/packages
./home-server/gitops/platform/services/compute/vm-catalog/standard
./home-server/gitops/platform/services/compute/computeinstance
./home-server/gitops/platform/services/compute/backup-automation
./home-server/gitops/platform/ui/kubevirt-manager
./home-server/gitops/platform/services/databases/percona-mysql
./home-server/gitops/platform/services/databases/databaseinstance
./home-server/gitops/platform/services/databases/database-branch
./home-server/gitops/workloads/databases/smoke/database-branch-smoke/source
./home-server/gitops/workloads/databases/smoke/database-branch-smoke/preview
./home-server/gitops/workloads/databases/smoke/percona-mysql-smoke
./home-server/gitops/workloads/vms/production
```

## Validation Plan

Run all validation through the Nix development environment.

Repository validation:

```sh
nix develop -c pytest -q tests/policy
nix develop -c scripts/ci/gitops-preflight.sh offline
git diff --check
```

Targeted render checks:

```sh
nix develop -c kubectl kustomize platform/gitops/clusters/plain-talos
nix develop -c kubectl kustomize platform/gitops/infrastructure
nix develop -c kubectl kustomize platform/gitops/control-plane
nix develop -c kubectl kustomize platform/gitops/resources
```

Controller checks:

```sh
nix develop -c bash -lc 'cd platform/controllers/database-branch && go test ./...'
nix develop -c bash -lc 'cd platform/controllers/computeinstance-automation && go test ./...'
```

After merge:

```sh
nix develop -c flux -n flux-system reconcile source git flux-system
nix develop -c flux -n flux-system reconcile kustomization flux-system --with-source
nix develop -c flux -n flux-system get kustomizations
```

Expected live state:

- all Flux Kustomizations remain `Ready=True`;
- no generated resources are committed;
- `ComputeInstance/vm-workloads/debian-12-lan` remains ready;
- `DatabaseInstance/database-branch-smoke/app-main` remains healthy;
- database branch preview smoke resources are not unintentionally created;
- controller deployments keep their existing images unless intentionally
  changed.

## Migration Risks

The largest risks are:

- Flux points to a path that no longer exists;
- scripts or tests still reference `home-server/...`;
- docs become misleading after the move;
- image build scripts publish from the wrong controller path;
- CI validates old paths but not new paths;
- Git history becomes hard to review because many files move at once.

Mitigation:

- keep the migration commit mostly path-only;
- avoid behavioral changes in the same commit;
- keep Flux Kustomization names stable;
- run offline preflight before pushing;
- run live Flux reconcile after merge;
- update docs and scripts in the same change.

## Non-Goals

- Do not redesign the Platform API in the same change.
- Do not introduce ZITADEL, Kyverno, or the portal in the same change.
- Do not change namespace names, Kubernetes resource names, CRD names, or
  controller images as part of the layout migration.
- Do not move generated runtime resources into Git.
