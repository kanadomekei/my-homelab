# Self-Managed KubeVirt/CDI

This is the plain Kubernetes virtualization control plane skeleton.

## Source Versions

```text
KubeVirt: v1.6.3
CDI:      v1.64.0
```

Official install references:

- KubeVirt operator and `KubeVirt` CR:
  https://kubevirt.io/user-guide/cluster_admin/installation/
- CDI operator and `CDI` CR:
  https://kubevirt.io/user-guide/storage/containerized_data_importer/

## Target Shape

| Area | Target |
| --- | --- |
| KubeVirt namespace | `kubevirt` |
| CDI namespace | Upstream default from CDI operator |
| VM workload namespace | `vm` |
| CDI scratch StorageClass | Explicit `ceph-block` |
| Owner | Plain platform GitOps |

## Cutover Gate

Before enabling:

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

Then apply after the virtualization ownership boundary is clear:

```bash
kubectl apply -k home-server/gitops/virtualization/kubevirt-cdi-self-managed
```

The `kustomization.yaml` references the upstream release manifests and local CRs
that encode the desired home-cloud defaults.
