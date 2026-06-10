# Database Multi-Engine Runtime Plan

This note records how `DatabaseInstance` and `DatabaseBranch` should evolve
from the current CloudNativePG-only MVP into a multi-engine database platform.

## Current Runtime

The current durable database runtime is:

```text
postgres-cloudnativepg
```

It is implemented by:

- `DatabaseInstance` XRD and the `cloudnativepg-databaseinstance`
  Composition;
- CloudNativePG `Cluster` objects generated through provider-kubernetes;
- `DatabaseBranch` controller logic that creates temporary CloudNativePG
  clusters and runs `pg_dump --schema-only | psql`.

This is intentionally PostgreSQL-only today. The public API already uses
platform kinds, but the implementation still has CloudNativePG and PostgreSQL
details inside the controller and Composition.

## Next Runtime Choice

The next database runtime is:

```text
mysql-percona
```

Use **Percona Operator for MySQL based on Percona Server for MySQL**, not the
Percona XtraDB Cluster operator, as the first MySQL runtime.

Reasons:

- it is lighter than Vitess and better suited to the first MySQL PoC;
- it keeps the platform close to ordinary MySQL semantics;
- it exposes explicit backup and restore custom resources;
- it supports S3-compatible backup storage, which fits Ceph RGW or MinIO later;
- it is a better stepping stone before a heavier `mysql-vitess` runtime.

The operator is installed as a platform service in:

```text
gitops/platform/services/databases/percona-mysql
```

The first install is operator-only. It does not create a MySQL database
instance yet. The Helm release uses chart `ps-operator` version `1.1.0` and
runs in `percona-mysql-system`.

## Runtime Names

Use stable runtime identifiers in docs, tests, labels, and future status:

| Runtime | Engine | Operator | Purpose |
| --- | --- | --- | --- |
| `postgres-cloudnativepg` | `postgres` | CloudNativePG | Current durable PostgreSQL and branch MVP |
| `mysql-percona` | `mysql` | Percona Server for MySQL Operator | Next MySQL runtime PoC |
| `mysql-vitess` | `mysql` | Vitess Operator | Future PlanetScale-like exploration |

Do not add TiDB, CockroachDB, or YugabyteDB to the API before the runtime
adapter boundary exists and a concrete PoC is selected.

## API Direction

Keep `DatabaseInstance` and `DatabaseBranch` as platform APIs. Do not expose raw
operator CRDs to workload users.

The current API can stay mostly unchanged while there is only one production
runtime. Before adding MySQL instances to the user-facing API, introduce one of
these selection models:

```yaml
spec:
  engine: mysql
  runtime: mysql-percona
```

or the preferred longer-term model:

```yaml
spec:
  classRef:
    name: mysql-percona-small
```

`DatabaseClass` is the preferred stable direction because it can own defaults
for engine, runtime, version, storage, backup policy, monitoring, and size
without growing the user-facing `DatabaseInstance` spec too quickly.

## Standard Connection Contract

Every runtime should expose a platform-normalized connection Secret. Runtime
specific operator Secrets should be treated as implementation details.

Required keys:

```text
host
port
database
username
password
uri
```

PostgreSQL runtimes may additionally expose PostgreSQL-specific keys, and MySQL
runtimes may expose MySQL-specific keys, but application examples should prefer
`uri` or the normalized key set.

## DatabaseBranch Adapter Boundary

The `DatabaseBranch` controller should be split into common reconcile logic and
runtime adapters before MySQL branch support is implemented.

Common flow:

```text
read DatabaseBranch
  -> read source DatabaseInstance
  -> resolve runtime adapter
  -> create branch database runtime resources
  -> wait for branch connection Secret
  -> run schema copy Job
  -> update status
  -> clean up generated resources on delete or TTL expiry
```

Runtime adapter responsibilities:

| Responsibility | `postgres-cloudnativepg` | `mysql-percona` |
| --- | --- | --- |
| Branch database resource | CloudNativePG `Cluster` | PerconaServerMySQL or temporary MySQL resource |
| Readiness check | CloudNativePG status | Percona status |
| Schema copy | `pg_dump --schema-only | psql` | `mysqldump --no-data | mysql` |
| Connection Secret | CloudNativePG app Secret | normalized Secret derived from Percona Secret |
| Cleanup selector | platform branch labels | platform branch labels |

The first refactor should not change the CRD shape or user-visible behavior. It
should move the current CloudNativePG code behind a `postgres-cloudnativepg`
adapter and keep the existing smoke tests passing.

## Capability Matrix

Do not assume all engines support the same branch behavior.

| Capability | `postgres-cloudnativepg` | `mysql-percona` | `mysql-vitess` |
| --- | --- | --- | --- |
| Durable instance | yes | planned | future |
| Schema-only branch | yes | planned PoC | future |
| Data branch | no | no | possible but separate design |
| Online backup | future | operator-backed candidate | future |
| Restore API | future | operator-backed candidate | future |
| PlanetScale-like workflow | partial | partial | closest long-term fit |

## Implementation Order

1. Keep CloudNativePG as the only active `DatabaseInstance` and
   `DatabaseBranch` runtime.
2. Install the Percona Server for MySQL operator as a platform service.
3. Refactor the `DatabaseBranch` controller internally to use runtime adapters.
   The first internal adapter boundary is now in place for
   `postgres-cloudnativepg`; the public CRD behavior is unchanged.
4. Add a disposable `mysql-percona` smoke namespace and one manually managed
   MySQL runtime object.
5. Design `DatabaseClass` before exposing MySQL through `DatabaseInstance`.
6. Add `mysql-percona` schema-only branch support only after the normalized
   connection Secret contract is tested.

## Non-Goals

- Do not create production MySQL workloads as part of the operator install.
- Do not expose raw Percona CRDs as the long-term user API.
- Do not add Vitess before ordinary MySQL runtime behavior is understood.
- Do not promise identical branch semantics across PostgreSQL and MySQL.
