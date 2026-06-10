# Percona MySQL Smoke

This path creates the first disposable `mysql-percona` runtime smoke cluster.

The `PerconaServerMySQL` object is intentionally kept in
`percona-mysql-system` as an operator smoke workload. `DatabaseInstance`
MySQL resources can create runtime objects in workload namespaces because the
operator watches all namespaces. Keep this smoke cluster small and unsafe-only
for validation:

- one MySQL pod;
- one HAProxy pod;
- `unsafeFlags.mysqlSize: true`;
- `unsafeFlags.proxySize: true`;
- `2Gi` Ceph-backed PVC.
- `4Gi` MySQL memory limit to avoid bootstrap-time OOM during InnoDB Cluster
  initialization.

Keep `spec.backup.pitr.enabled: false` explicit even though backup is disabled.
Percona Operator for MySQL 1.1.0 reads that field while updating status, and a
missing `backup` block can make the reconciler panic before HAProxy and status
are fully reconciled.

This is not a production MySQL shape. It exists to validate the operator,
status fields, generated Services, and Secret format independently from the
Crossplane-backed `DatabaseInstance` API.
