# Scripts

Scripts are grouped by when and how they are used.

```text
ci/       Repository validation used by GitHub Actions and preflight checks.
ops/      Operator workflows that act on the live cluster.
smoke/    Temporary resource checks for validating a capability.
build/    Artifact and image build or upload helpers.
lib/      Shared shell helpers; not executed directly.
```

`ci/` should stay fast and mostly repository-focused. It may read the cluster
only in explicit live modes.

`ops/` scripts are for human-operated maintenance such as status checks,
backups, lifecycle actions, and recovery drills.

`smoke/` scripts create temporary resources and should clean them up.

`build/` scripts produce or upload artifacts such as VM images.

`lib/` is reserved for reusable functions. It is created only when a shared
helper is introduced.

Current examples:

- `ci/gitops-preflight.sh`: GitHub Actions and local GitOps validation.
- `ops/status-check.sh`: daily, weekly, and quarterly operator checks.
- `ops/computeinstance-*.sh`: ComputeInstance lifecycle, backup, and restore
  operations.
- `ops/databasebranch-preview-yaml.sh`: generate a PR preview
  `DatabaseBranch` manifest with PR and application repository metadata.
- `ops/databasebranch-preview-gitops.sh`: create or delete a preview
  `DatabaseBranch` manifest under the GitOps preview path and update its
  `kustomization.yaml`.
- `smoke/*-smoke-test.sh` and `smoke/*-canary.sh`: disposable validation
  workflows.
- `build/nixos-computeinstance-image-upload.sh`: VM image artifact upload.
- `build/computeinstance-automation-image-publish.sh`: publish the Go
  controller-runtime image for ComputeInstance automation.
- `build/database-branch-controller-image-publish.sh`: publish the
  DatabaseBranch controller image.
