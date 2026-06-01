# Argo CD

Argo CD is installed by Flux as cluster infrastructure. It is used for
user-facing Cozystack Apps and application resources.

Access:

```text
https://argocd.taild5011b.ts.net/
```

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
Application: argocd/home-apps
Path: home-server/apps
Prune: false
Self-heal: true
```
