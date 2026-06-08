# VM Workloads

This directory contains GitOps-managed persistent VM requests.

Each VM should live in its own subdirectory with:

- `vmclaim.yaml`: the user-facing VM request;
- `ssh-public-key.yaml` or an `ExternalSecret`: input public SSH keys.

Keep `namespace.yaml` at this level. The standard VM catalog grants
`vm-workloads/default` clone access in the source `vm-images` namespace.

Do not commit generated KubeVirt `VirtualMachine`, SSH `Service`, or cloud-init
`Secret` resources. Crossplane creates those from the `VMClaim`.

`vm-workloads` temporarily keeps Flux pruning disabled during the direct
KubeVirt YAML to `VMClaim` migration. After the generated resources are
confirmed healthy under Crossplane, re-enable pruning for this Kustomization.

The first persistent VM request is:

| VMClaim | SSH IP | User | Size | Image |
| --- | --- | --- | --- | --- |
| `debian-12-lan` | auto from `vm-lan` | `kanadome` | `small` | `debian-12` |

The production VM LAN IP range is managed in
`gitops/infrastructure/network/cilium-l2`.
