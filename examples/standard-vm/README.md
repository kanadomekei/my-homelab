# Standard VM Examples

These examples create the first Debian 12 VM from the standard VM catalog.

Apply `debian-12-cloudinit.example.yaml` after replacing the public SSH key,
then apply `debian-12.yaml`. The VM is created with `runStrategy: Manual`, so
it does not boot until `virtctl start debian-12-demo` is run.

`debian-12.yaml` also creates a `ClusterIP` SSH Service with the VM selector.
Use `virtctl ssh` or `virtctl port-forward` for local operator access. Apply
`debian-12-nodeport.yaml` when a direct LAN NodePort is desired.

`debian-12-lan-gitops/` is the previous direct GitOps version of the persistent
LAN VM. Keep it as a reference only. The live VM workload is now represented by
`platform/gitops/resources/vms/production/debian-12-lan/computeinstance.yaml`; Crossplane generates the
concrete `VirtualMachine`, SSH `Service`, and cloud-init `Secret`.
