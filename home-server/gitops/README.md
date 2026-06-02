# GitOps

This directory contains control-plane GitOps resources.

- `cluster/`: Flux-managed infrastructure resources such as Helm repositories,
  Helm releases, namespaces, Argo CD setup, Knative syncs, and platform add-ons.
- `flux/`: Bootstrap/sync resources for the `home-cloud` Flux Kustomization.

Flux syncs the repository path `./home-server`. Argo CD is installed by Flux and
then manages tenant resources under `../apps/`.
