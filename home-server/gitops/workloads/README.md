# Workloads

Actual requested resources live here: ComputeInstances, database clusters, apps, and
virtual cluster instances.

Keep generated resources out of this tree. For example, a VM workload should
store a `ComputeInstance` and any required input Secret or `ExternalSecret`,
but not the Crossplane-generated KubeVirt `VirtualMachine`, SSH `Service`, or
cloud-init `Secret`. The existing `VMClaim` workload is transitional during the
ComputeInstance migration.
