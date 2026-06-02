# GitOps

This directory contains control-plane GitOps resources.

- `platform/`: Core Cozystack/Tailscale resources.
- `argocd/`: Argo CD installation and Argo CD application definitions.
- `observability/`: LGTM, Beyla, Grafana dashboard, and related values.
- `crossplane/`: Crossplane installation and values.
- `backup/`: Velero installation and values.
- `knative/`: Flux Kustomizations for pinned Knative manifests.
- `flux/`: Bootstrap/sync resources for the `home-cloud` Flux Kustomization.

Flux syncs the repository path `./home-server`. Argo CD is installed by Flux and
then manages tenant resources under `../apps/`.
