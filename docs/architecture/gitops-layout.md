# GitOps YAML Layout

## Layers

```text
platform/gitops/
  infrastructure/
  control-plane/
  resources/
```

`infrastructure` is the cluster substrate. A problem here can affect many
services or the whole cluster.

`control-plane` is the IaaS/PaaS layer. It contains self-service APIs,
catalogs, platform operators, and platform UIs.

`resources` is where actual requested resources live: ComputeInstances, database
clusters, apps, and virtual cluster instances.

Inside `resources`, use resource type first and environment second, such as
`vms/production`, `apps/production`, `databases/smoke`, and
`virtual-clusters/dev`.

## Ownership Rule

Git stores user intent and platform configuration.

Keep these in Git:

- platform APIs such as `ComputeInstance`;
- database cluster declarations such as CloudNativePG `Cluster`;
- Crossplane `CompositeResourceDefinition`, `Composition`, and
  `ProviderConfig`;
- Flux `Kustomization`, `HelmRelease`, and `HelmRepository`;
- Cilium IP pools and L2 policies;
- RBAC, policy, catalogs, and operator installation inputs;
- input public keys or `ExternalSecret` resources that a claim needs.

Do not commit controller-generated resources:

- Crossplane-generated KubeVirt `VirtualMachine` objects;
- Crossplane-generated SSH `Service` objects;
- generated cloud-init `Secret` objects;
- intermediate managed resources;
- exported YAML with `status`, `managedFields`, or generated owner references.

## Current VM Flow

```text
Git
  -> Flux applies ComputeInstance
    -> Crossplane renders concrete resources
      -> KubeVirt runs the VM
      -> Cilium assigns a LAN LoadBalancer IP
```

The live persistent VM request is
`platform/gitops/resources/vms/production/debian-12-lan/computeinstance.yaml`. The old direct
KubeVirt YAML is kept only as an example under
`examples/standard-vm/debian-12-lan-gitops/`.
