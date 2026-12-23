# Documentation

- `design/`: active design notes for the home-cloud platform direction.
- `current-state.md`: what runs in the cluster today.
- `architecture.md` and `architecture/`: how the cluster and the GitOps layers
  are structured.
- `operations.md`: daily operation command map.
- `runbooks/`: step-by-step procedures and restore drill evidence.
- `reference/`: component and capability references.
- `examples/`: example manifests used by tests and runbooks.
- `decisions/`: architecture decision records.

## Platform Design

Read these first when discussing the next platform architecture:

1. `design/platform/home-cloud-platform-vision.md`: overall product and architecture
   direction for the future multi-tenant, AI-native developer platform.
2. `design/repository/repository-layout-migration.md`: current repository layout and
   directory ownership.
3. `design/database/database-multi-engine.md`: database runtime direction.
4. `design/database/databasebranch-preview-integration.md`: preview database lifecycle
   and GitHub/portal integration boundary.
5. `design/compute/computeinstance-next-phase.md`: VM API, disk lifecycle, backup, and
   restore direction.
6. `design/compute/vm-future-directions.md`: deferred Kairos, NixOS, and App VM ideas.

When a `design/` document and an operational one disagree, check the live cluster
and fix the one that is wrong. Scripts and tests read files under `runbooks/` and
`examples/`, so update them when moving those paths.
