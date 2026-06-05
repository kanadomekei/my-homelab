# Argo CD

Argo CD is installed by Flux as cluster infrastructure. It is used for
platform application resources under `home-server/apps/`.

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

Managed applications:

```text
Project: argocd/platform-apps
Applications:
  argocd/platform-apps-vm
  argocd/platform-apps-databases
  argocd/platform-apps-storage
  argocd/platform-apps-networking
Paths:
  home-server/apps/vm
  home-server/apps/databases
  home-server/apps/storage
  home-server/apps/networking
Default destinations:
  platform-apps-vm: vm
  platform-apps-databases: tenant-root
  platform-apps-storage: tenant-root
  platform-apps-networking: apps
Prune:
  platform-apps-vm: true
  platform-apps-databases: false
  platform-apps-storage: false
  platform-apps-networking: true
Self-heal: true
```

Orphan warnings stay enabled on the `platform-apps` project. The project ignores
only VM namespace resources that are intentionally managed by Flux outside the
Argo VM app:

```text
vm/Secret garage-kairos-cdi-s3-credentials
vm/CiliumNetworkPolicy allow-dns-for-kairos-image-import
vm/CiliumNetworkPolicy allow-garage-kairos-image-import
```

These resources support Kairos image import from Garage. They stay outside the
Argo VM app because the Garage credential is SOPS-managed by Flux.
