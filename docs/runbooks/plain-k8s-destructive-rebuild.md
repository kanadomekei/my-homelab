# Plain Kubernetes Destructive Rebuild

This runbook is for intentionally reinstalling the three Talos nodes and
rebuilding `home-cloud` as a plain Kubernetes cluster.

## Target

```text
Plain Talos Linux
  -> Kubernetes
  -> Cilium
  -> Rook/Ceph
```

This rebuild covers the base cluster first. After the base is healthy, Flux
reconciles the installed add-ons from `k8s/clusters/plain-talos`.

Do not use this as the first restore drill. Practice the non-destructive
tabletop section first, and run namespace/PVC restore drills from
`velero-restore-drill.md`.

## Nodes

| Role | Hostname | IP | Install disk | Ceph OSD target |
| --- | --- | --- | --- | --- |
| control plane | `talos-70c40` | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| control plane | `talos-1bf2c` | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| control plane | `talos-e39bb` | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

## Local Generated Files

Destructive rebuild uses local, uncommitted files under:

```text
.local/plain-talos-rebuild/
.local/vault-init.json
.local/vault-snapshots/
```

These files contain Talos PKI, Vault unseal material, and Vault secret data.
They must not be committed. The rebuild is not recoverable without off-cluster
copies of the Talos material, Vault unseal material, and R2 credentials.

## Procedure

1. Generate the machine configs with `talos/render.sh`. For an empty cluster, follow
   "An empty cluster" in `talos/README.md` first.
2. PXE boot the target node.
3. Select the matching plain Talos install entry.
4. Apply the matching machine config if needed.
5. Bootstrap `talos-70c40` only. The other two join its etcd by themselves; wait for
   each to become a full member.
6. Install Cilium from GitOps with kube-proxy replacement and L2 announcements.
   Talos machine config should keep `cluster.proxy.disabled: true`. Then remove
   the default flannel CNI as described in `talos/README.md`.
7. Install Rook/Ceph and confirm `ceph-block`.

## GitOps And Velero Recovery Order

After the base Talos/Kubernetes/Rook/Ceph layer is healthy, recover the
GitOps-managed platform and application data in this order:

1. Bootstrap Flux from Git at `k8s/clusters/plain-talos`. The units install in the
   order of their dependencies. `secret-store` becomes ready only when Vault is
   unsealed, and everything that needs a Secret waits for it.
2. Confirm that the units `cilium`, `rook-ceph` and `external-secrets` are ready.
3. Restore Vault from its newest Raft snapshot and unseal it. Use the original unseal
   keys. See `vault-manual-unseal.md`.
4. If there is no Vault snapshot, recreate at least these secrets:
   - `secret/data/velero/cloudflare-r2`;
   - `secret/data/velero/kopia`, with the **old** password, or the file backups
     cannot be read;
   - `secret/data/cloudflare/home-lab-tunnel`;
   - app secrets that must exist before their HelmReleases reconcile.
5. Confirm `BackupStorageLocation/r2` is `Available`.
6. Restore application namespaces from Velero. For GitOps-managed namespaces,
   exclude Flux and External Secrets resources unless controller recovery is
   the explicit goal.
7. Restore stateful PVCs in this order:
   - Vault from Raft snapshot first, Velero PVC restore only as a fallback;
   - Kite with the GitOps-safe restore procedure;
   - the VM disk, see "Restoring The VM For Real" in `velero-restore-drill.md`;
   - other app namespaces.
8. Reconcile Flux and compare restored state with Git desired state.

Do not restore old Vault data over a healthy Vault cluster unless the intended
outcome is a full point-in-time rollback of every Vault-backed secret.

## Validation

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy --ignore-not-found
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl get storageclass
flux get all -A --status-selector ready=false
kubectl -n velero get backupstoragelocation r2
kubectl -n velero get schedule
kubectl -n vault get pods
```

Expected:

- all nodes are `Ready`;
- Cilium and Cilium Envoy are ready on every node, and kube-proxy is absent;
- Ceph is `HEALTH_OK`;
- `ceph-block` is present;
- Flux not-ready output is empty;
- Velero R2 backup location is `Available`;
- Velero schedules are `Enabled`;
- Vault Pods are running and unsealed.
