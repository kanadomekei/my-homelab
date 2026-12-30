# Architecture

Versions are in the manifests, not here. This page holds what Git cannot show.

## Nodes

| Node | Role | IP | Notes |
| --- | --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` | Ceph OSD on `/dev/nvme0n1p5` |
| `talos-1bf2c` | control plane | `192.168.11.3` | Ceph OSD on `/dev/nvme0n1p5` |
| `talos-e39bb` | control plane | `192.168.11.11` | Ceph OSD on `/dev/nvme0n1p5` |
| `talos-hyperv-a6` | optional worker | `192.168.11.12` | Hyper-V VM on the Windows PC `A6`; may be off at any time |

The three control planes also run normal workloads. The cluster keeps working while
any one of them is down, and stops accepting changes when two are down. Restart or
change them one at a time: wait until etcd has three members, Ceph is clean and the
Vault member is unsealed again.

`kubectl` uses the shared address `192.168.11.220`, which moves to another control
plane when its holder stops. After a sudden power loss that took about a minute in a
rehearsal; until then, use a node address. `talosctl` always uses the node addresses.
Inside the cluster, KubePrism (`localhost:7445`) finds a working API server.

`cluster.controlPlane.endpoint` stays `https://192.168.11.10:6443`. It is also the
issuer name of the service account tokens, so changing it would invalidate them.

The onboard network port of `talos-70c40` (`eno1`, `1c:83:41:29:9b:e1`) is
broken. The node uses a USB adapter (Realtek RTL8153, `ec:1a:c3:49:99:4c`), which
the Talos config selects by MAC address.

The Ubuntu PC (`192.168.11.16`) is not part of the cluster. It runs the
[local LLM](reference/local-llm.md) and stores the etcd and Vault backups.

## How The Parts Depend On Each Other

```text
Talos -> Kubernetes -> Cilium
                    -> Rook/Ceph -> Vault -> External Secrets -> everything with a password
                    -> cert-manager, KubeVirt, CDI
```

Vault needs Ceph for its disks and a person to unseal it. Until then, existing
Secrets keep working but new ones are not created.

## Flux Units

Each directory below `k8s/core`, `k8s/platform` and `k8s/workloads` is one Flux
Kustomization, declared in `k8s/clusters/plain-talos/units`. One broken component
therefore does not block the others.

- An object that needs a CRD from a chart goes in a separate unit
  (`*-config`, `secret-store`) that depends on the chart's unit. Otherwise an empty
  cluster could never apply the first unit.
- Units with data or shared services use `deletionPolicy: Orphan`, and their
  namespaces and HelmReleases use `prune: disabled`. Removing them from Git does
  not delete them; delete them by hand when that is really wanted.
- Do not commit what a controller creates, such as Backups, Jobs, or exported
  YAML with `status`.

## Decisions

| Decision | Reason |
| --- | --- |
| Vault with manual unseal, not encrypted files in Git | The repository is public, and an encrypted file in it stays readable forever once its key leaks |
| Plain KubeVirt manifests, no Crossplane or own API (2026-12-30) | There is one VM and one user. The own platform APIs, portal and controllers cost more than they saved. The code is kept at the tag `archive/platform-20261230` |
| Three control planes with etcd timeouts of 500 ms and 5 s (2026-12-30) | One failed node no longer stops the cluster. Ceph shares the system disks, and a disk paused for 2 s under load; the default 1 s timeout would change the leader each time |
| The LLM runs on the PC, not in the cluster | It must work while the cluster is down |
| VM disks are copied to R2 while the VM runs | The copy survives a loss of Ceph, and nobody has to stop the VM |
| Pod access to Vault, monitoring and Ceph is limited by network policy | Any other Pod could otherwise read metrics or reach the storage |
