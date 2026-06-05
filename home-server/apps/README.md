# Apps

Application resources live here and are managed by Argo CD.

New manifests should use ordinary Kubernetes APIs where possible. Do not add new
Cozystack-specific app APIs here unless there is no practical Kubernetes-native
alternative.

- `vm/`: direct KubeVirt VM manifests and VM cleanup helpers.
- `databases/`: database application resources.
- `storage/`: bucket and storage application resources.
- `networking/`: Traefik routes, app ingress resources, and smoke tests.

The VM and networking apps use pruning. Persistent resources should only enable
destructive pruning when deletion is intentional and documented.
