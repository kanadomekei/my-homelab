# Upgrade Talos And Kubernetes

Never do both at once, never skip a minor version, and never touch two nodes at a time.

## Before

1. Read the release notes and the
   [Talos support matrix](https://docs.siderolabs.com/talos/latest/getting-started/support-matrix).
   The target must also be supported by Cilium, KubeVirt and Rook.
2. The checks must pass, and the etcd and Vault backups must be from today:

   ```bash
   systemctl --user start etcd-backup vault-backup offsite-backup
   nix develop -c scripts/ops/status-check.sh daily
   ```

3. `talosctl version --client` must be at least the minor version of the target Talos. An older
   one refuses to upgrade Kubernetes. Refresh it with `nix flake update nixpkgs`.
4. Have the unseal keys ready. A node restart seals the Vault member on that node.
5. The VM stops while its node restarts.

## Talos

Go through every minor version, with its newest patch. For each node, the optional worker
first and the node that runs the VM last:

```bash
ip=192.168.11.3 version=v1.13.14
source talos/versions.env
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd set noout
nix develop -c talosctl -e $ip -n $ip upgrade --image $TALOS_INSTALLER:$version
```

For the optional worker add `--drain=false`: `talosctl` cannot get the access it needs to
drain from a node that is not a control plane, and stops before the restart.

Continue with the next node only when all of this is true:

- the node is `Ready` and `talosctl version` shows the new version;
- `talosctl etcd status` shows three full members with one leader;
- Vault on this node is unsealed (`vault-manual-unseal.md`);
- `ceph status` shows three OSDs up and every placement group `active+clean`.

After the last node, run `ceph osd unset noout`. If a node does not come up, choose the
previous version in its boot menu, or run `talosctl rollback`. Talos 1.14 also moves etcd
from 3.6 to 3.7. Do not count on a rollback once every member runs the new etcd.

## Kubernetes

No node restarts, but each API server does, one after the other:

```bash
nix develop -c talosctl -e 192.168.11.10 -n 192.168.11.10 upgrade-k8s --to 1.35.12 --dry-run
nix develop -c talosctl -e 192.168.11.10 -n 192.168.11.10 upgrade-k8s --to 1.35.12
```

There is no way back to an older minor version except an etcd restore.

## After

Change `talos/versions.env` to the new versions, render, and apply the configs as in
[talos/README.md](../../talos/README.md) until the dry run shows no difference. Then run
`status-check.sh weekly`.

Last done on 2026-12-31: Talos 1.12.6 to 1.13.14 to 1.14.9, then Kubernetes 1.34.3 to
1.35.12. Each control plane took about four minutes. Kubernetes 1.36 needs a newer Cilium
first: 1.19 supports up to 1.35. Check KubeVirt too.
