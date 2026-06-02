# Config Index

This directory contains Flux-managed values and manifests.

- `argocd/`: Argo CD Helm values.
- `beyla/`: Grafana Beyla Helm values.
- `cozystack/`: Cozystack package, MetalLB, monitoring, and storage manifests.
- `crossplane/`: Crossplane Helm values.
- `grafana/`: Grafana Operator dashboards.
- `knative/`: Pinned Knative CRDs and component manifests.
- `lgtm/`: LGTM Helm values and Tailscale ingress.
- `tailscale/`: Tailscale-exposed ingress resources.
- `talm/`: Talos/talm chart and rendered node snapshots.
- `velero/`: Velero Helm values.

Secrets live in `../secrets/` and must be SOPS-encrypted before commit.
