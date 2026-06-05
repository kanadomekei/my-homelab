# Plain Talos Cluster Overlay

This is the future replacement-cluster overlay for the Cozystack retirement
track.

It is not referenced by the current cluster root. Do not apply it to the
existing Cozystack cluster.

## Includes

| Path | Purpose |
| --- | --- |
| `../../gitops/storage/rook-ceph-target` | Rook/Ceph target manifests with suspended HelmReleases |
| `../../gitops/virtualization/kubevirt-cdi-self-managed` | Self-managed KubeVirt/CDI baseline with CDI scratch on `ceph-block` |

Current app, ingress, Garage, backup, and observability manifests will be added
after each one is checked for cluster-domain, namespace, and StorageClass
portability.

## Validation

Render and scan this overlay without applying it:

```bash
home-server/scripts/validate-plain-cluster-bootstrap.sh
```

The validation intentionally fails if rendered manifests contain direct
references to legacy platform assumptions such as Cozystack app APIs,
`tenant-root`, `svc.cozy.local`, or LINSTOR CSI.
