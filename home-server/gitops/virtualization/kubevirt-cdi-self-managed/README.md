# Self-Managed KubeVirt/CDI

This is the future plain Kubernetes virtualization control plane skeleton.

Do not apply it to the current Cozystack cluster. The current cluster already
has Cozystack-owned KubeVirt/CDI:

```text
cozy-kubevirt/kubevirt
cozy-kubevirt-cdi/kubevirt-cdi
cozy-kubevirt-cdi/kubevirt-cdi-operator
```

Applying this directory to the same cluster would create a second ownership path
for cluster-scoped virtualization resources and is not a supported transition.

## Source Versions

The initial pinned versions match the currently running Cozystack-managed
components so the later migration starts from a known-good baseline:

```text
KubeVirt: v1.6.3
CDI:      v1.64.0
```

Official install references:

- KubeVirt operator and `KubeVirt` CR:
  https://kubevirt.io/user-guide/cluster_admin/installation/
- CDI operator and `CDI` CR:
  https://kubevirt.io/user-guide/storage/containerized_data_importer/

## Target Differences From Current Cozystack Install

| Area | Current Cozystack install | Target self-managed install |
| --- | --- | --- |
| KubeVirt namespace | `cozy-kubevirt` | `kubevirt` |
| CDI namespace | `cozy-kubevirt-cdi` | Upstream default from CDI operator |
| VM workload namespace | `vm` | `vm` |
| CDI scratch StorageClass | Effective `replicated` | Explicit `ceph-block` |
| Monitoring namespace | `tenant-root` | Do not hardcode `tenant-root`; integrate later with the selected observability stack |
| Owner | Cozystack Package -> Flux HelmRelease | Plain platform GitOps |

## Cutover Gate

Use this only after one of these is true:

1. A separate plain Kubernetes cluster exists.
2. The current Cozystack-managed KubeVirt/CDI installation has been intentionally
   removed and there are no live VMs/DataVolumes depending on it.

Before cutover:

1. Stop or migrate all live VMs.
2. Back up VM manifests and important disks.
3. Confirm Rook/Ceph is the target storage layer.
4. Confirm `ceph-block` can provision PVCs and CDI DataVolumes.
5. Confirm CDI scratch PVCs use `ceph-block`.
6. Verify `vm` namespace RBAC, NetworkPolicy, and Garage CDI credentials.

## Apply Pattern

For a future cluster, render this directory with:

```bash
kubectl kustomize home-server/gitops/virtualization/kubevirt-cdi-self-managed
```

Then apply only in a cluster where Cozystack is not managing KubeVirt/CDI:

```bash
kubectl apply -k home-server/gitops/virtualization/kubevirt-cdi-self-managed
```

The `kustomization.yaml` references the upstream release manifests and local CRs
that encode the desired home-cloud defaults.

