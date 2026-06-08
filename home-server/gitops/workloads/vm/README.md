# VM Workloads

This directory contains GitOps-managed persistent VM requests.

Each VM should live in its own subdirectory with:

- `computeinstance.yaml`: the user-facing VM request;
- `ssh-public-key.yaml` or an `ExternalSecret`: input public SSH keys.

`debian-12-lan` still uses the legacy `vmclaim.yaml` during the no-data-loss
migration to `ComputeInstance`.

Keep `namespace.yaml` at this level. The standard VM catalog grants
`vm-workloads/default` clone access in the source `vm-images` namespace.

Do not commit generated KubeVirt `VirtualMachine`, SSH `Service`, or cloud-init
`Secret` resources. Crossplane creates those from the `ComputeInstance`.

Flux pruning is enabled for `vm-workloads`. The first direct KubeVirt YAML to
Crossplane-managed VM request migration has been verified with Crossplane-owned
objects healthy.

The first persistent VM request is:

| VM request | SSH IP | User | Size | Image |
| --- | --- | --- | --- | --- |
| `debian-12-lan` | auto from `vm-lan` | `kanadome` | `small` | `debian-12` |

The production VM LAN IP range is managed in
`gitops/infrastructure/network/cilium-l2`.
