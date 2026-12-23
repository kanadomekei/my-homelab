# Repository Layout Migration

This note records the current repository layout direction after moving away
from the earlier `home-server/` wrapper and then splitting runtime state from
platform source code.

## Goals

- Keep custom platform software under `platform/`.
- Keep Flux and Kubernetes desired state under `k8s/`.
- Keep development, bootstrap, CI, and operational helpers under `dev/`.
- Keep examples with the rest of the documentation under `docs/examples/`.
- Keep the top-level directory list short and easy to scan.
- Avoid changing Kubernetes namespace names, resource names, CRD names, or
  Flux `Kustomization.metadata.name` values as part of layout cleanup.

## Target Layout

```text
my-homelab/
  platform/
    api/
    portal/
    controllers/
    database/

  k8s/
    clusters/
    infrastructure/
    control-plane/
    resources/

  dev/
    scripts/
    bootstrap/
    nix/

  docs/
    design/
    runbooks/
    reference/
    examples/
    decisions/
    architecture/

  tests/
```

## Directory Meaning

| Path | Meaning |
| --- | --- |
| `platform/api` | Future Go Platform API. |
| `platform/portal` | Future SvelteKit portal. |
| `platform/controllers` | Kubernetes controllers owned by this platform. |
| `platform/database` | Database migration inputs validated by CI. |
| `k8s/clusters` | Flux entrypoints and cluster definitions. |
| `k8s/infrastructure` | Cluster substrate: networking, storage, security, backup, observability, virtualization, and serverless foundations. |
| `k8s/control-plane` | Platform control plane: Crossplane, platform APIs, catalogs, database operators, registry, platform UIs, and virtual-cluster services. |
| `k8s/resources` | Concrete VM, DB, app, virtual-cluster, smoke, and production resource requests. |
| `dev/scripts` | CI, operational, build, smoke, and developer helper scripts. |
| `dev/bootstrap` | Cluster bootstrap, reinstall, PXE, and disaster-recovery inputs. |
| `dev/nix` | Nix helper notes and future Nix modules or package definitions. |
| `docs/design` | Active platform design notes and staged implementation plans. |
| `docs/runbooks`, `docs/reference` | Operational procedures and component references. |
| `docs/examples`, `docs/decisions`, `docs/architecture` | Example manifests, decision records, and architecture descriptions. |
| `tests` | Repository policy tests and future smoke test harnesses. |

## Mapping

```text
platform/gitops
  -> k8s

scripts
  -> dev/scripts

bootstrap
  -> dev/bootstrap

nix
  -> dev/nix

database
  -> platform/database

examples
  -> docs/examples
```

The existing `platform/api`, `platform/portal`, and `platform/controllers`
directories remain under `platform/`.

## Flux Path Migration

Flux should reconcile the root path from:

```text
./platform/gitops/clusters/plain-talos
```

to:

```text
./k8s/clusters/plain-talos
```

All child `Kustomization.spec.path` values should use `./k8s/...`.
Flux `Kustomization.metadata.name` values stay stable, because this is only a
repository layout change.

## Validation Plan

Run validation through the Nix development environment:

```sh
nix develop -c pytest -q tests/policy
nix develop -c dev/scripts/ci/gitops-preflight.sh offline
git diff --check
```

Targeted render checks:

```sh
nix develop -c kubectl kustomize k8s/clusters/plain-talos
nix develop -c kubectl kustomize k8s/infrastructure
nix develop -c kubectl kustomize k8s/control-plane
nix develop -c kubectl kustomize k8s/resources
```

Controller checks:

```sh
nix develop -c bash -lc 'cd platform/controllers/database-branch && go test ./...'
nix develop -c bash -lc 'cd platform/controllers/computeinstance-automation && go test ./...'
```

After merge, reconcile Flux:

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
- database branch preview smoke resources are not unintentionally created.

## Risks

- Flux points to a path that no longer exists.
- Scripts or tests still reference old top-level directories.
- Documentation examples drift from the actual paths.
- CI validates old paths but not the new paths.

Mitigations:

- keep the migration commit path-focused;
- run offline preflight before pushing;
- keep Flux object names stable;
- patch the live root Flux path after merge if the live cluster still points at
  the old root path.
