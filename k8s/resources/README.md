# Resources

Actual requested resources live here: ComputeInstances, database clusters,
apps, and virtual cluster instances.

Resources are organized by resource type first, then environment:

```text
apps/
  production/
databases/
  smoke/
virtual-clusters/   # none at the moment
  dev/
vms/
  production/
```

Keep generated resources out of this tree. For example, a VM workload should
store a `ComputeInstance` and any required input Secret or `ExternalSecret`,
but not the Crossplane-generated KubeVirt `VirtualMachine`, SSH `Service`, or
cloud-init `Secret`.

Do not commit controller outputs, execution results, or temporary test
resources such as Velero `Backup`/`Restore`, CronJob `Job`/`Pod`, or helper
Pods.

Database branch smoke resources live under
`databases/smoke/database-branch-smoke`. Flux applies `source/` before
`preview/` so the source schema exists before `DatabaseBranch` copies it. The
durable `source/` path stores the desired `DatabaseInstance` and source schema
seed Job. The `preview/` path is populated only while a temporary branch preview
is open, then emptied so Flux prunes the branch object. It does not store
generated CloudNativePG Pods, PVCs, Services, or connection Secrets.

See `../../docs/architecture/gitops-architecture.md` for the full layer model and placement
rules.
