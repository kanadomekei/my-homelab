# Database

This directory stores database development inputs that are validated by CI.

The first supported path is PostgreSQL migrations for the database branching
MVP. Atlas validates these migrations with a disposable PostgreSQL dev database
before changes are merged.

Current layout:

- `migrations/postgres`: SQL migrations used by the first CloudNativePG and
  DatabaseBranch MVP path.

Atlas validation:

```bash
nix develop -c home-server/scripts/ci/atlas-migrate-lint.sh
```

The Atlas `--dev-url` used by CI points at a GitHub Actions PostgreSQL service.
For local runs, start an empty disposable PostgreSQL database and pass
`ATLAS_DEV_URL` if it is not available at the default local URL. Do not point it
at a production or long-lived branch database.
