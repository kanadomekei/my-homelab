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

`lib/` is reserved for reusable functions.
