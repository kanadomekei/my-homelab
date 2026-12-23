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
| worker | `talos-1bf2c` | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| worker | `talos-e39bb` | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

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

1. Generate or update plain Talos machine configs.
2. PXE boot the target node.
3. Select the matching plain Talos install entry.
4. Apply the matching machine config if needed.
5. Bootstrap the control plane.
6. Install Cilium from GitOps with kube-proxy replacement and L2 announcements.
   Talos machine config should keep `cluster.proxy.disabled: true`. Then remove
   the default flannel CNI as described in
   `dev/bootstrap/plain-talos/patches/README.md`.
7. Install Rook/Ceph and confirm `ceph-block`.

## GitOps And Velero Recovery Order

After the base Talos/Kubernetes/Rook/Ceph layer is healthy, recover the
GitOps-managed platform and application data in this order:

1. Bootstrap Flux from Git at `k8s/clusters/plain-talos`.
2. Confirm Flux controllers, Cilium, Rook/Ceph, Vault, External Secrets, and
   Velero are healthy.
3. Manually unseal Vault.
4. Restore or recreate the minimum Vault secrets required by ESO:
   - `secret/data/velero/cloudflare-r2`;
   - `secret/data/cloudflare/home-lab-tunnel`;
   - app secrets that must exist before their HelmReleases reconcile.
5. Confirm `BackupStorageLocation/r2` is `Available`.
6. Restore application namespaces from Velero. For GitOps-managed namespaces,
   exclude Flux and External Secrets resources unless controller recovery is
   the explicit goal.
7. Restore stateful PVCs in this order:
   - Vault from Raft snapshot first, Velero PVC restore only as a fallback;
   - Kite with the GitOps-safe restore procedure;
   - VM PVCs with VM stopped and CSI snapshots;
   - other app namespaces.
8. Reconcile Flux and compare restored state with Git desired state.

Do not restore old Vault data over a healthy Vault cluster unless the intended
outcome is a full point-in-time rollback of every Vault-backed secret.

## Current Rook/Ceph Status

Checked on 2026-06-08:

- all three nodes are `Ready`;
- `/dev/nvme0n1p5` is labeled `r-osd-data` on all three nodes;
- `rook-ceph-osd-0` runs on `talos-70c40`;
- `rook-ceph-osd-1` runs on `talos-e39bb`;
- `rook-ceph-osd-2` runs on `talos-1bf2c`;
- Ceph health is `HEALTH_OK`;
- all PGs are `active+clean`;
- `ceph-block` is available as the target StorageClass;
- Cilium is installed with kube-proxy replacement and L2 announcements;
- Talos has kube-proxy disabled through `cluster.proxy.disabled: true`;
- the production VM LAN pool is `192.168.11.240-192.168.11.249`;
- `ComputeInstance/vm-workloads/debian-12-lan` is the first persistent VM request and
  receives SSH exposure from the `vm-lan` pool;
- Flux reconciles Vault, External Secrets Operator, Kite, Cilium,
  Cloudflare Tunnel, Rook/Ceph, KubeVirt, CDI, KubeVirt Manager, and the Kata
  RuntimeClass;
- Talos nodes are currently running the `kata-containers` system extension.

## Rebuild Tabletop Evidence

Checked on 2026-06-07 without destructive changes:

- local recovery files exist:
  - `.local/plain-talos-rebuild/kube/kubeconfig`;
  - `.local/plain-talos-rebuild/talosconfig`;
  - `.local/vault-init.json`;
- Vault Raft snapshot exists locally with mode `0600`:
  - `.local/vault-snapshots/vault-raft-20260607125638.snap`;
- all nodes are `Ready`;
- Ceph health is `HEALTH_OK`;
- `BackupStorageLocation/r2` is `Available`;
- Flux has no not-ready Kustomizations or HelmReleases;
- Vault Pods are `1/1 Running`;
- Velero schedules are enabled:
  - daily resource and app-data backups;
  - weekly resource and app-data backups;
  - monthly resource and app-data backups;
- restore drill evidence exists:
  - namespace restore smoke: `manual-smoke-20260607112156`;
  - Kite PVC restore: `manual-kite-20260607111848`;
  - KubeVirt VM PVC CSI snapshot restore:
    `manual-kubevirt-vm-pvc-20260607131129`;
  - Vault Raft snapshot backup:
    `.local/vault-snapshots/vault-raft-20260607125638.snap`.

This evidence proves the current cluster has the required recovery inputs. It
does not replace an actual destructive rebuild drill.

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
- Cilium and Cilium Envoy are `3/3`;
- kube-proxy is `3/3` while Cilium kube-proxy replacement is disabled, and
  absent after Cilium kube-proxy replacement is enabled;
- Ceph is `HEALTH_OK`;
- `ceph-block` is present;
- Flux not-ready output is empty;
- Velero R2 backup location is `Available`;
- Velero schedules are `Enabled`;
- Vault Pods are running and unsealed.
