# PostgreSQL Migrations

This directory is the initial Atlas migration directory for the database
branching MVP.

For now it contains only a smoke migration. The purpose is to prove the CI
contract before application-specific migrations and `DatabaseInstance` resources
exist.

Run locally:

```bash
nix develop -c home-server/scripts/ci/atlas-migrate-lint.sh
```

The default Atlas dev database URL is:

```text
postgres://postgres:postgres@127.0.0.1:5432/postgres?sslmode=disable&search_path=public
```

In GitHub Actions this URL points to a disposable PostgreSQL service container.
For local runs, either provide an equivalent local disposable database or set
`ATLAS_DEV_URL` explicitly. It is used only for migration replay and linting,
and it is not a `DatabaseBranch`.
