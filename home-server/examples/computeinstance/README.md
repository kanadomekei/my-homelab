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
kubectl apply -f home-server/examples/computeinstance/debian-12.example.yaml
kubectl -n vm-workloads get computeinstances.platform.kanadome.com
kubectl -n vm-workloads get vm,svc,pvc
```

Supported examples:

| File | Image |
| --- | --- |
| `debian-12.example.yaml` | `debian-12` |
| `ubuntu-24-04.example.yaml` | `ubuntu-24.04` |
| `fedora-44.example.yaml` | `fedora-44` |
| `nixos-26-05.example.yaml` | `nixos-26.05` |

`storage.deletionPolicy: Delete` removes the generated root `DataVolume` and
PVC when the `ComputeInstance` is deleted. Use `Retain` only when the generated
root disk should survive request deletion.

`backup.enabled`, `backup.schedule`, and `backup.retention` are policy inputs
for Velero CSI snapshot runbooks and future automation. They do not create a
Velero `Schedule` automatically yet.

For migration or recovery testing with an existing bootable root PVC, review:

```bash
home-server/examples/computeinstance/debian-12-existing-root-pvc.example.yaml
```

Delete the claim to delete the generated KubeVirt resources:

```bash
kubectl -n vm-workloads delete computeinstance debian-12-computeinstance-demo
```
