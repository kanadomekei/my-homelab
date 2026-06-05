# Bootstrap

This directory contains files used for initial cluster creation, reinstall, or
disaster recovery. These files are not part of the active Flux Kustomization.

- `talm/`: Talos/talm chart and rendered node configuration snapshots.
- `cozystack/`: Cozystack platform, MetalLB, and LINSTOR reference manifests
  used during bootstrap or recovery.
- `plain-talos/`: Future plain Talos + Rook/Ceph + self-managed KubeVirt/CDI
  bootstrap plan. This is design material only and is not used by the current
  cluster.
- `flux/`: Flux GitRepository/Kustomization bootstrap manifest for syncing this
  repository.

Treat these files as rebuild inputs. Do not apply destructive Talos operations
unless the recovery plan explicitly calls for it.
