# Hyper-V Talos Stoppable Worker

This runbook manages the optional Talos worker hosted by Hyper-V on Windows
host `A6`. It is compute-only capacity: the VM is not a control-plane node and
must not become a Ceph MON, MGR, or OSD host.

Run Linux-side commands from `/home/kanadome/prod/my-homelab` through
`nix develop` or `nix develop -c`. Run Hyper-V commands from an elevated
PowerShell session on `A6`, either locally or through Windows OpenSSH.

## Current Configuration

| Setting | Value | Reason |
| --- | --- | --- |
| Windows host | `A6` / `A6.local` | Physical Hyper-V host on the cluster LAN. Its address comes from DHCP and changes (`192.168.11.2` on 2026-12-23), so use the name. |
| VM | `talos-hyperv-a6` | Matches the Kubernetes Node hostname. |
| Role | worker, stoppable | Adds optional compute without carrying control-plane or Ceph durability. |
| Talos | `v1.12.6` | Matches the physical Talos nodes. |
| Kubernetes | `v1.34.3` | Supplied by the existing cluster machine config. |
| VM generation | 2 | UEFI-based Hyper-V VM. |
| Secure Boot | disabled | Hyper-V cannot enroll the custom keys used by Talos Secure Boot images. |
| vCPU | 12 | Uses most logical processors for Kubernetes while retaining four for light Windows work. |
| Memory | 16 GiB fixed | Predictable kubelet capacity while retaining about 12 GiB for Windows and Hyper-V overhead. |
| System VHDX | dynamic 100 GiB | Holds Talos and ephemeral container data, not Ceph OSD data. |
| External switch | `Talos-LAN` | Bridges the VM directly onto `192.168.11.0/24`. |
| VM address | `192.168.11.12/24` | Static address configured by Talos. |
| Gateway and DNS | `192.168.11.1` | Existing LAN router. |
| Static MAC | `00:15:5D:0B:05:00` | Keeps Talos NIC name `enx00155d0b0500` stable after rebuild. |
| Automatic start | `StartIfRunning`, 60 s delay | The worker returns after a Windows restart if it was running, and stays off if it was stopped on purpose. |
| Automatic stop | `ShutDown` | Hyper-V requests guest shutdown, but an operator must drain first. |
| Checkpoints | standard and automatic checkpoints disabled | Prevents rollback of Kubernetes/Talos node identity and local runtime state. |
| Nested virtualization | disabled | Ordinary Pods work; KubeVirt reports zero KVM devices on this Node. |

Kubernetes scheduling policy:

```text
platform.kanadome.com/node-class=stoppable
platform.kanadome.com/stoppable=true:PreferNoSchedule
```

`PreferNoSchedule` discourages general workloads from using optional capacity
but does not prevent required DaemonSets such as Cilium, Ceph CSI, Rook
discover, monitoring, and Velero node-agent from running.

## Tracked And Local Inputs

Tracked, non-secret inputs:

```text
dev/scripts/ops/hyperv-talos-worker.ps1
dev/bootstrap/plain-talos/patches/talos-hyperv-a6.yaml
```

Local generated inputs containing Talos PKI:

```text
.local/plain-talos-rebuild/base/worker.yaml
.local/plain-talos-rebuild/patches/common.yaml
.local/plain-talos-rebuild/nodes/talos-hyperv-a6-worker.yaml
```

Never commit the rendered worker machine config, kubeconfig, or talosconfig.

## Copy The Hyper-V Script To A6

From the Linux development host:

```bash
nix develop -c scp \
  dev/scripts/ops/hyperv-talos-worker.ps1 \
  t052k@A6.local:C:/ProgramData/Talos/hyperv-talos-worker.ps1
```

Inspect the current VM:

```bash
nix develop -c ssh t052k@A6.local \
  'powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:/ProgramData/Talos/hyperv-talos-worker.ps1 -Action Status'
```

## Provision A New VM

The `Ensure` action creates the external switch when absent, downloads and
verifies the Talos ISO, creates the VM and dynamic VHDX, fixes the MAC address,
disables manual and automatic checkpoints and Secure Boot, and optionally
starts the VM. Creating an external switch can briefly interrupt the Windows
LAN connection.

Run on `A6` from elevated PowerShell:

```powershell
C:\ProgramData\Talos\hyperv-talos-worker.ps1 `
  -Action Ensure `
  -StartAfterEnsure
```

`Ensure` refuses to change an existing running VM. Drain and stop it before
reapplying configuration. It also refuses to overwrite an orphaned VHDX.

## Generate The Worker Machine Config

Generate the secret-bearing final config only under `.local`:

```bash
nix develop -c talosctl machineconfig patch \
  .local/plain-talos-rebuild/base/worker.yaml \
  --patch @.local/plain-talos-rebuild/patches/common.yaml \
  --patch @dev/bootstrap/plain-talos/patches/kubelet-serving-certificates.yaml \
  --patch @dev/bootstrap/plain-talos/patches/talos-hyperv-a6.yaml \
  --output .local/plain-talos-rebuild/nodes/talos-hyperv-a6-worker.yaml
```

Before applying it, confirm the maintenance-mode hardware names:

```bash
nix develop -c talosctl --nodes 192.168.11.12 get links --insecure
nix develop -c talosctl --nodes 192.168.11.12 get disks --insecure
```

Expected:

- MAC `00:15:5D:0B:05:00` belongs to `enx00155d0b0500`;
- the 100 GiB virtual disk is `/dev/sda`;
- `/dev/sr0` is the installer DVD and must not be selected.

Apply the worker config:

```bash
nix develop -c talosctl \
  --nodes 192.168.11.12 \
  apply-config \
  --insecure \
  --file .local/plain-talos-rebuild/nodes/talos-hyperv-a6-worker.yaml
```

Wait for registration:

```bash
nix develop -c kubectl wait \
  node/talos-hyperv-a6 \
  --for=condition=Ready=true \
  --timeout=180s
```

After Talos is installed and the Node is Ready, eject the ISO:

```powershell
C:\ProgramData\Talos\hyperv-talos-worker.ps1 -Action EjectIso
```

## Planned Stop

Drain before every intentional stop, including Windows maintenance:

```bash
nix develop -c kubectl drain talos-hyperv-a6 \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --timeout=120s
```

`--delete-emptydir-data` permits deletion of disposable local Pod data. Do not
run it if an application incorrectly treats `emptyDir` as durable storage.
Persistent application data must use Ceph or another external data service.

Stop the VM from elevated PowerShell:

```powershell
C:\ProgramData\Talos\hyperv-talos-worker.ps1 -Action Stop
```

The Node remains registered, cordoned, and eventually `NotReady`. The control
plane and all three Ceph OSD hosts remain on physical Talos nodes.

## Automatic Start

After a Windows restart, Hyper-V starts the VM again only if it was running when
Windows shut down. `Ensure` applies this setting, but it requires the VM to be
off. To change a running VM, use elevated PowerShell on `A6`:

```powershell
Set-VM -Name talos-hyperv-a6 `
  -AutomaticStartAction StartIfRunning `
  -AutomaticStartDelay 60
```

A Node that was drained before the restart stays cordoned, so uncordon it as
described below. While Windows sleeps, the Node is `NotReady`.

After changing `hyperv-talos-worker.ps1` in this repository, copy it to
`C:\ProgramData\Talos` on `A6`. An older copy resets automatic start to `Nothing`
when `Ensure` runs.

## Start And Return To Service

Start the VM:

```powershell
C:\ProgramData\Talos\hyperv-talos-worker.ps1 -Action Start
```

Wait for Talos, Cilium, and Ceph CSI, then make it schedulable:

```bash
nix develop -c kubectl wait \
  node/talos-hyperv-a6 \
  --for=condition=Ready=true \
  --timeout=180s

nix develop -c kubectl -n kube-system wait \
  --for=condition=Ready pod \
  --field-selector spec.nodeName=talos-hyperv-a6 \
  --timeout=180s

nix develop -c kubectl uncordon talos-hyperv-a6
```

Verify the node-specific DaemonSets:

```bash
nix develop -c kubectl get pods -A \
  --field-selector spec.nodeName=talos-hyperv-a6 \
  -o wide
```

At minimum, Cilium and the RBD CSI nodeplugin must be Ready before placing
normal workloads on the Node.

## Rebuild After VM Loss

This Node carries no Ceph OSD and no unique control-plane state. Rebuilding it
requires the tracked script and patch plus the off-cluster copy of the existing
Talos base worker configuration.

1. Confirm the VM is permanently gone or powered off.
2. Cordon and drain it if it is still reachable.
3. Delete the stale Kubernetes Node object only after the old VM is off:

   ```bash
   nix develop -c kubectl delete node talos-hyperv-a6
   ```

4. If Hyper-V still has a broken VM, remove only that exact VM. Preserve or
   rename the old VHDX for recovery rather than deleting it immediately.
5. Run `Ensure -StartAfterEnsure` on `A6`.
6. Regenerate and apply the Talos worker machine config.
7. Wait for Ready, eject the ISO, and validate networking and Ceph CSI.

Do not restore a Hyper-V checkpoint of an old Kubernetes Node. Recreate the VM
from the current machine config instead.

## Validation

```bash
nix develop -c kubectl get nodes -o wide
nix develop -c cilium status --wait-duration 30s
nix develop -c kubectl -n rook-ceph get ds \
  rook-ceph.rbd.csi.ceph.com-nodeplugin
nix develop -c kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
nix develop -c kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
```

Expected:

- four Kubernetes Nodes are Ready while the optional worker is running;
- Cilium and Cilium Envoy are `4/4`;
- RBD CSI nodeplugin is `4/4`;
- Ceph remains `HEALTH_OK` with exactly three OSDs;
- `talos-hyperv-a6` does not appear in `ceph osd tree`;
- the stoppable label and `PreferNoSchedule` taint are present.

## Nested Virtualization

The default is disabled. The Node can run normal Kubernetes workloads and use
Ceph PVCs, but reports `devices.kubevirt.io/kvm: 0`, so KubeVirt VM workloads
cannot use it. To opt in, drain and stop the Node, then run:

```powershell
C:\ProgramData\Talos\hyperv-talos-worker.ps1 `
  -Action Ensure `
  -ExposeVirtualizationExtensions
```

Start the VM, wait for Ready, verify the KVM allocatable resource, and
uncordon. Nested virtualization is optional and should not be enabled merely
for ordinary Pods.
