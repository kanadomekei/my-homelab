# Plain Talos Cluster Overlay

This is the future replacement-cluster overlay for the Cozystack retirement
track.

It is not referenced by the current cluster root. Do not apply it to the
existing Cozystack cluster.

## Includes

| Path | Purpose |
| --- | --- |
| `namespaces.yaml` | Portable `apps` and `vm` namespaces |
| `garage/` | Garage target overlay using `ceph-block` values |
| `traefik/` | Traefik target overlay using `ceph-block` ACME persistence |
| `observability/` | LGTM target overlay using `cluster.local` and `ceph-block` values |
| `argocd/` | Argo CD target overlay without current-cluster Application resources |
| `kite/` | Kite target overlay using `ceph-block` values |
| `backup/` | Velero target overlay with encrypted R2 credentials |
| `apps-networking/` | Portable public/private Traefik smoke app routes |
| `../../secrets/traefik` | SOPS-managed Cloudflare API token secret for Traefik ACME |
| `../../gitops/storage/rook-ceph-target` | Rook/Ceph target manifests with suspended HelmReleases |
| `../../gitops/virtualization/kubevirt-cdi-self-managed` | Self-managed KubeVirt/CDI baseline with CDI scratch on `ceph-block` |

Current app, ingress, Garage, backup, and observability manifests will be added
after each one is checked for cluster-domain, namespace, secret, and
StorageClass portability.

Traefik is now included with the existing SOPS-managed Cloudflare API token
secret. The remaining review point is whether the replacement cluster should
keep the same Cloudflare token or use a separately scoped token.

## Validation

Render and scan this overlay without applying it:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The validation intentionally fails if rendered manifests contain direct
references to legacy platform assumptions such as Cozystack app APIs,
`tenant-root`, `svc.cozy.local`, or LINSTOR CSI.
