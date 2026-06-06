# GitOps

This directory contains control-plane GitOps resources.

- `platform/`: Core namespaces and platform smoke resources.
- `argocd/`: Argo CD installation and Argo CD application definitions.
- `observability/`: LGTM, Beyla, Grafana dashboard, and related values.
- `kite/`: Kite Kubernetes dashboard and Tailscale ingress.
- `backup/`: Velero installation and values.
- `storage/`: Rook/Ceph target manifests.
- `knative/`: Flux Kustomizations for pinned Knative manifests.
- `actions-runner/`: GitHub Actions runner controller and runner scale set.

Flux syncs the repository path `./home-server`. Argo CD is installed by Flux and
then manages tenant resources under `../apps/`.

Flux bootstrap resources live in `../bootstrap/flux/`.
