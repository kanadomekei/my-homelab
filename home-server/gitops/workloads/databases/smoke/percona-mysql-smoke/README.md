# Percona MySQL Smoke

This path creates the first disposable `mysql-percona` runtime smoke cluster.

The Percona operator currently runs with `watchAllNamespaces: false`, so the
`PerconaServerMySQL` object is intentionally created in `percona-mysql-system`.
Keep this smoke cluster small and unsafe-only for validation:

- one MySQL pod;
- one HAProxy pod;
- `unsafeFlags.mysqlSize: true`;
- `unsafeFlags.proxySize: true`;
- `2Gi` Ceph-backed PVC.

This is not a production MySQL shape. It exists to validate the operator,
status fields, generated Services, and Secret format before exposing MySQL
through `DatabaseInstance`.
