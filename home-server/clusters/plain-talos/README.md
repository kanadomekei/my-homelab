# Plain Talos Cluster Overlay

This is the future replacement-cluster overlay for the Cozystack retirement
track.

It is not referenced by the current cluster root. Do not apply it to the
existing Cozystack cluster.

## Includes

| Path | Purpose |
| --- | --- |
| `namespaces.yaml` | Portable `apps` and `vm` namespaces |
| `../../gitops/storage/rook-ceph-target` | Rook/Ceph target manifests with suspended HelmReleases |
| `../../gitops/virtualization/kubevirt-cdi-self-managed` | Self-managed KubeVirt/CDI baseline with CDI scratch on `ceph-block` |

Current app, ingress, Garage, backup, and observability manifests will be added
after each one is checked for cluster-domain, namespace, secret, and
StorageClass portability.

Garage and Traefik are not included yet. Their current manifests are ordinary
Kubernetes/Helm resources, but their active values still reference current
cluster storage or current-cluster secrets. A Garage replacement overlay exists
under `garage/`, but it should stay out of this top-level overlay until Garage
secrets and the public/internal exposure choice are reviewed.

## Validation

Render and scan this overlay without applying it:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The validation intentionally fails if rendered manifests contain direct
references to legacy platform assumptions such as Cozystack app APIs,
`tenant-root`, `svc.cozy.local`, or LINSTOR CSI.
