# Workloads

Actual requested resources live here: ComputeInstances, database clusters, apps, and
virtual cluster instances.

Keep generated resources out of this tree. For example, a VM workload should
store a `ComputeInstance` and any required input Secret or `ExternalSecret`,
but not the Crossplane-generated KubeVirt `VirtualMachine`, SSH `Service`, or
cloud-init `Secret`.

Do not commit controller outputs, execution results, or temporary test
resources such as Velero `Backup`/`Restore`, CronJob `Job`/`Pod`, or helper
Pods.

See `../../docs/architecture/gitops-architecture.md` for the full layer model and placement
rules.
