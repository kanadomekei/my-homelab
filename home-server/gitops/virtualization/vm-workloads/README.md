# VM Workloads

This directory contains GitOps-managed persistent VMs.

Each VM should live in its own subdirectory with:

- `cloudinit.yaml`: public SSH keys and guest bootstrap data;
- `service-ssh.yaml`: the LAN SSH LoadBalancer Service;
- `virtualmachine.yaml`: the KubeVirt `VirtualMachine`.

Keep `namespace.yaml` at this level. The standard VM catalog grants
`vm-workloads/default` clone access in the source `vm-images` namespace.

The first persistent VM is:

| VM | SSH IP | User | Size | Image |
| --- | --- | --- | --- | --- |
| `debian-12-lan` | `192.168.11.240` | `kanadome` | `vm-standard-small` | `debian-12-genericcloud-amd64` |

The production VM LAN IP range is managed in `gitops/network/cilium-l2`.
