# Rook/Ceph Target

This directory is the target storage stack for the future plain Talos +
Kubernetes cluster.

It is intentionally not referenced by the current `home-server/kustomization.yaml`.
The current cluster still runs the disposable `rook-ceph-poc`, where Ceph OSDs
sit on LINSTOR-backed PVCs. This target directory is for the replacement cluster
or an approved rebuild window.

## Safety Defaults

- HelmReleases are `suspend: true`.
- `cephClusterSpec.storage.nodes` is empty.
- `useAllDevices` is `false`.
- No current `r-linstor-data` partition is referenced.

Before enabling this target:

1. Choose the OSD devices or partitions.
2. Confirm they do not contain required data.
3. Update `cluster-values.yaml` with explicit `nodes[].devices[]`.
4. Set the operator HelmRelease to `suspend: false`.
5. Reconcile the operator and confirm CRDs exist.
6. Set the cluster HelmRelease to `suspend: false`.
7. Confirm `ceph-block` provisions PVCs and becomes the only default class.

## Intended StorageClasses

| StorageClass | Backend | Intended use |
| --- | --- | --- |
| `ceph-block` | RBD | Default PVCs, databases, Garage, KubeVirt disks |

CephFS and RGW are intentionally disabled initially. Add them only when a
specific workload needs RWX or Ceph object buckets.
