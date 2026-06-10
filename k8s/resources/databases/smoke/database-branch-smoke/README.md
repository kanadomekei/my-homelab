# Database Branch Smoke

This workload validates the first GitOps-managed `DatabaseInstance` and
schema-only `DatabaseBranch` flow.

- `source/` creates `DatabaseInstance/app-main` and seeds one source table with
  one source row.
- `preview/` is the temporary PR-like slot for a `DatabaseBranch` and preview
  verification workload. It is empty after the smoke branch is closed.

Flux applies `source/` first and waits for it before applying `preview/`.
