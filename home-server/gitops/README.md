# GitOps

This directory contains control-plane GitOps resources.

- `platform/`: Core Cozystack/Tailscale resources.
- `argocd/`: Argo CD installation and Argo CD application definitions.
- `observability/`: LGTM, Beyla, Grafana dashboard, and related values.
- `kite/`: Kite Kubernetes dashboard and Tailscale ingress.
- `crossplane/`: Crossplane installation and values.
- `backup/`: Velero installation and values.
- `storage/`: Rook/Ceph PoC manifests and storage migration notes.
- `virtualization/`: Future self-managed KubeVirt/CDI skeleton; not applied in
  the current Cozystack cluster.
- `knative/`: Flux Kustomizations for pinned Knative manifests.
- `garage/`: Garage object storage for Kairos image distribution.
- `actions-runner/`: GitHub Actions runner controller and runner scale set.

Flux syncs the repository path `./home-server`. Argo CD is installed by Flux and
then manages tenant resources under `../apps/`.

Flux bootstrap resources live in `../bootstrap/flux/`.
