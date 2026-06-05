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
| `../../gitops/storage/rook-ceph-target` | Rook/Ceph target manifests with suspended HelmReleases |
| `../../gitops/virtualization/kubevirt-cdi-self-managed` | Self-managed KubeVirt/CDI baseline with CDI scratch on `ceph-block` |

Current app, ingress, Garage, backup, and observability manifests will be added
after each one is checked for cluster-domain, namespace, secret, and
StorageClass portability.

Traefik is not included yet. Its current manifests are ordinary Kubernetes/Helm
resources, but the chart values require the Cloudflare API token secret. A
Traefik replacement overlay exists under `traefik/`, but it should stay out of
this top-level overlay until the secret plan is reviewed.

## Validation

Render and scan this overlay without applying it:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The validation intentionally fails if rendered manifests contain direct
references to legacy platform assumptions such as Cozystack app APIs,
`tenant-root`, `svc.cozy.local`, or LINSTOR CSI.
