# Documentation

This directory is intentionally small at the top level.

- `design/`: active design notes for the home-cloud platform direction.
- `archive/`: older references, runbooks, examples, decisions, and current-state
  notes that are still useful but no longer part of the main discussion flow.

## Start Here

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

## Archive

`archive/` contains the previous operational documentation set:

- `archive/architecture/` and `archive/architecture.md`
- `archive/reference/`
- `archive/runbooks/`
- `archive/examples/`
- `archive/decisions/`
- `archive/current-state.md`
- `archive/operations.md`

These files are not deleted because they still contain useful operational
history, examples, and command references. Treat them as historical material
unless a newer `design/` document says otherwise.
