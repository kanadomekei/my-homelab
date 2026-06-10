# Design Notes

This directory records active design work that is not yet a durable
architecture decision or an operator runbook.

Use it for:

- next-phase API design;
- option comparison before implementation;
- staged implementation plans.

Current notes:

- `computeinstance-next-phase.md`: ComputeInstance disk lifecycle, backup,
  restore, and UI/API design.
- `database-branch-mvp.md`: CloudNativePG, schema-only DatabaseBranch, Atlas
  lint, and TTL cleanup design for the first database branching MVP.
- `database-multi-engine.md`: staged plan for keeping CloudNativePG as
  `postgres-cloudnativepg` while exposing Percona Server for MySQL as the
  `mysql-percona` runtime.
- `databasebranch-preview-integration.md`: GitHub Actions, repository dispatch,
  GitOps PR, and future portal boundary for preview DatabaseBranch creation.
- `home-cloud-platform-vision.md`: target multi-tenant, AI-native developer
  platform architecture before detailed Platform API design.
- `repository-layout-migration.md`: one-shot repository migration from the
  `home-server/` layout to `platform/`, top-level docs, scripts, tests, and nix.
- `vm-future-directions.md`: deferred Kairos, bootable-container, NixOS, and
  App VM design and validation plan.

Once a design becomes stable, move the durable decision into
`../decisions/` or fold the current-state details into the relevant reference
doc.
