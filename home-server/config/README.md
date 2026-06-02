# Config Index

This directory contains large or lower-level configuration snapshots. Active
Flux-managed platform add-ons live under `../gitops/`.

- `cozystack/`: Cozystack package, MetalLB, and storage reference manifests.
- `knative/`: Pinned Knative CRDs and component manifests.
- `talm/`: Talos/talm chart and rendered node snapshots.

Secrets live in `../secrets/` and must be SOPS-encrypted before commit.
