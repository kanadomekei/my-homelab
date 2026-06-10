# DatabaseInstance Examples

These files show user-facing `DatabaseInstance` manifests. They are examples
only and are not applied by Flux.

- `postgres-cloudnativepg.example.yaml`: durable PostgreSQL backed by
  CloudNativePG.
- `mysql-percona.example.yaml`: durable MySQL backed by Percona Operator for
  MySQL.

`DatabaseBranch` currently supports only `postgres-cloudnativepg` sources.
The `mysql-percona` example creates a durable MySQL runtime, but it does not
yet create a normalized application Secret or support schema-only branches.
