# Database Branch Smoke

This workload validates the first GitOps-managed `DatabaseInstance` and
schema-only `DatabaseBranch` flow.

- `source/` creates `DatabaseInstance/app-main` and seeds one source table with
  one source row.
- `preview/` creates `DatabaseBranch/app-main-pr-1` and verifies that the
  generated branch Secret can be consumed as `DATABASE_URL`.

Flux applies `source/` first and waits for it before applying `preview/`.
