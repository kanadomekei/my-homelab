# GitOps YAML Layout

## Layers

```text
home-server/gitops/
  infrastructure/
  platform/
  workloads/
```

`infrastructure` is the cluster substrate. A problem here can affect many
services or the whole cluster.

`platform` is the IaaS/PaaS layer. It contains self-service APIs, catalogs,
platform operators, and platform UIs.

`workloads` is where actual requested resources live: ComputeInstances, database
clusters, apps, and virtual cluster instances.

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
still `gitops/workloads/vm/debian-12-lan/vmclaim.yaml` during the
`VMClaim` to `ComputeInstance` transition. The old direct KubeVirt YAML is kept
only as an example under `examples/standard-vm/debian-12-lan-gitops/`.
