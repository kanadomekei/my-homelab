# Argo CD

Argo CD is installed by Flux as cluster infrastructure. It is used for
user-facing Cozystack Apps and application resources.

Access:

```text
https://argocd.internal.kanadome.com/
```

Username: `admin`

Get the initial admin password:

```bash
kubectl get secret -n argocd argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

Repository access:

- The GitHub repository is private.
- Argo CD uses a read-only deploy key stored as a Kubernetes Secret in the
  `argocd` namespace.
- Do not commit the private key to Git.

Ownership split:

- Flux manages Cozystack infrastructure and Argo CD itself.
- Argo CD manages resources under `home-server/apps/`.
- Do not put the same Kubernetes object under both Flux and Argo CD.

Initial application:

```text
Project: argocd/cozystack-apps
Applications:
  argocd/cozystack-apps-vm
  argocd/cozystack-apps-databases
  argocd/cozystack-apps-storage
  argocd/cozystack-apps-networking
Paths:
  home-server/apps/vm
  home-server/apps/databases
  home-server/apps/storage
  home-server/apps/networking
Prune:
  cozystack-apps-vm: true
  cozystack-apps-databases: false
  cozystack-apps-storage: false
  cozystack-apps-networking: false
Self-heal: true
```
