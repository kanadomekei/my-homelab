# Plain Talos Argo CD Overlay

This overlay installs Argo CD for the future plain Kubernetes cluster without
including the current `platform-apps-*` Argo CD Application resources.

It intentionally vendors only the Argo CD Helm resources needed for bootstrap
instead of referencing the full current-cluster base. The current Applications
still point at active current-cluster paths, so reintroduce replacement-cluster
Applications only after the app and VM paths are fully portable.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/argocd
```
