# ComputeInstance examples

These examples are not applied by Flux. They show the first self-service VM API
shape backed by Crossplane, provider-kubernetes, KubeVirt, CDI, Ceph, and
Cilium L2 LoadBalancer IPAM.

Create the SSH public key Secret in the same namespace as the `ComputeInstance`:

```bash
kubectl -n vm-workloads create secret generic kanadome-ssh-public-key \
  --from-file=key1=$HOME/.ssh/id_ed25519.pub
```

Then apply the example claim:

```bash
kubectl apply -f docs/archive/examples/computeinstance/debian-12.example.yaml
kubectl -n vm-workloads get computeinstances.platform.kanadome.com
kubectl -n vm-workloads get vm,svc,pvc
```

Supported examples:

| File | Image | Disk behavior |
| --- | --- | --- |
| `debian-12.example.yaml` | `debian-12` | Delete the generated disk with the VM request. |
| `debian-12-retain.example.yaml` | `debian-12` | Keep the generated disk after the VM request is deleted. |
| `debian-12-existing-root-pvc.example.yaml` | `debian-12` | Use an existing root PVC and always retain it. |
| `ubuntu-24-04.example.yaml` | `ubuntu-24.04` | Delete the generated disk with the VM request. |
| `fedora-44.example.yaml` | `fedora-44` | Delete the generated disk with the VM request. |
| `nixos-26-05.example.yaml` | `nixos-26.05` | Delete the generated disk with the VM request. |

Disk lifecycle status answers what happens when the `ComputeInstance` is
deleted:

| Status | Delete disk with VM | Keep generated disk | Use existing disk |
| --- | --- | --- | --- |
| `rootDiskSource` | `Generated` | `Generated` | `ExistingPVC` |
| `rootDiskManaged` | `true` | `true` | `false` |
| `rootDiskRetainedOnDelete` | `false` | `true` | `true` |

`backup.enabled`, `backup.schedule`, and `backup.retention` are policy inputs
for Velero CSI snapshot runbooks and future automation. They do not create a
Velero `Schedule` automatically yet.

Delete the claim to delete the generated KubeVirt resources. Depending on the
disk behavior above, the root disk may be deleted or retained:

```bash
kubectl -n vm-workloads delete computeinstance debian-12-computeinstance-demo
```
