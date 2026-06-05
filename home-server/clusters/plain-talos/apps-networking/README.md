# Plain Talos Networking Apps Overlay

This overlay includes ordinary app routing examples that are already portable
to the future plain Kubernetes cluster.

It currently includes the `home-lab-status` public/private smoke application
from `home-server/apps/networking`.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/apps-networking
```
