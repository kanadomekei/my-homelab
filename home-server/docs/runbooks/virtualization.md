# Virtualization Operations

Run from the repository root.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig
```

## KubeVirt And CDI Health

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n kubevirt get pods
kubectl -n cdi get cdi cdi
kubectl -n cdi get pods
kubectl -n kubevirt-manager get pods,svc
```

Expected:

- KubeVirt is `Deployed`;
- CDI is available;
- KubeVirt Manager Pods are running.

## Standard VM Catalog

The standard VM catalog stores reusable OS images and instance sizes. Flux
applies it after CDI and KubeVirt are ready.

```bash
flux -n flux-system get kustomization compute-vm-catalog
kubectl -n vm-images get datavolume,datasource,volumeclonesource,pvc
kubectl get virtualmachineclusterinstancetype
```

Expected:

- `DataVolume/vm-images/debian-12-genericcloud-amd64` is `Succeeded`;
- `DataSource/vm-images/debian-12-genericcloud-amd64` points at the imported
  PVC;
- `RoleBinding/vm-images/standard-vm-catalog-vm-workloads-default-cloner`
  allows `vm-workloads/default` to clone from the catalog;
- `vm-standard-small`, `vm-standard-medium`, and `vm-standard-large` exist.

The catalog `DataVolume` must keep `volumeMode: Filesystem`. The current
`ceph-block` environment failed validation when CDI imported a qcow2 image into
a block-mode PVC because the importer could not open `/dev/cdi-block-volume`.
It must also keep
`cdi.kubevirt.io/storage.bind.immediate.requested: "true"` because
`ceph-block` uses `WaitForFirstConsumer`; a standalone image catalog import has
no VM Pod consumer to trigger PVC binding.

## Persistent Standard Debian VM

The first GitOps-managed persistent VM request is
`ComputeInstance/vm-workloads/debian-12-lan`. Git stores the request and the
input public SSH key Secret. Crossplane generates the KubeVirt
`VirtualMachine`, cloud-init `Secret`, and SSH `Service`.

```bash
flux -n flux-system get kustomization vm-workloads
kubectl -n vm-workloads get computeinstances.platform.kanadome.com -o wide
kubectl -n vm-workloads get vm,vmi,datavolume,pvc,svc -o wide
VM_IP="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.lanIP}')"
ssh -i ~/.ssh/id_ed25519 "kanadome@${VM_IP}"
```

Expected:

- `ComputeInstance/debian-12-lan` exists and is not waiting for the SSH key Secret;
- `VirtualMachine/debian-12-lan` exists;
- `VirtualMachineInstance/debian-12-lan` is `Running` and `Ready`;
- `PVC/debian-12-lan-root` is `Bound`;
- `Service/debian-12-lan-ssh` has an external IP from
  `192.168.11.240-249`;
- SSH reaches the VM as user `kanadome`.

The production VM LAN range is `192.168.11.240-192.168.11.249`. Keep that
range excluded from the router DHCP scope before assigning more VM IPs.

## Planned ComputeInstance Restart

Use a planned restart when KubeVirt reports `RestartRequired=True` after VM
template changes. For `ComputeInstance` workloads, restart through
`spec.power` so the declarative desired state and the generated KubeVirt VM
stay aligned.

Preferred helper:

```bash
nix develop -c env \
  COMPUTEINSTANCE_LIFECYCLE_NAME=debian-12-lan \
  COMPUTEINSTANCE_LIFECYCLE_ACTION=planned-restart \
  COMPUTEINSTANCE_LIFECYCLE_REQUIRE_RESTART_REQUIRED=true \
  home-server/scripts/ops/computeinstance-lifecycle.sh
```

Use `COMPUTEINSTANCE_LIFECYCLE_REQUIRE_RESTART_REQUIRED=true` when the restart
is specifically meant to clear a KubeVirt `RestartRequired=True` condition. For
a normal maintenance reboot, omit it.

```bash
kubectl -n vm-workloads get vm debian-12-lan \
  -o jsonpath='{range .status.conditions[*]}{.type}={.status}{" reason="}{.reason}{"\n"}{end}'

kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Stopped"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan --for=delete --timeout=10m

kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Running"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan \
  --for=condition=Ready \
  --timeout=10m

VM_IP="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.lanIP}')"
ssh -i ~/.ssh/id_ed25519 "kanadome@${VM_IP}" 'hostname; ip addr show enp1s0'
```

Expected:

- `RestartRequired=True` disappears from the generated `VirtualMachine`;
- `VirtualMachineInstance/debian-12-lan` becomes `Running` and `Ready`;
- SSH works through the Cilium LoadBalancer IP.

## ComputeInstance Power And Resize

Use `spec.power` as the declarative power control:

```bash
nix develop -c env \
  COMPUTEINSTANCE_LIFECYCLE_NAME=debian-12-lan \
  COMPUTEINSTANCE_LIFECYCLE_ACTION=stop \
  home-server/scripts/ops/computeinstance-lifecycle.sh

nix develop -c env \
  COMPUTEINSTANCE_LIFECYCLE_NAME=debian-12-lan \
  COMPUTEINSTANCE_LIFECYCLE_ACTION=start \
  home-server/scripts/ops/computeinstance-lifecycle.sh
```

Equivalent manual commands:

```bash
kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Stopped"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan --for=delete --timeout=10m

kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Running"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan --for=condition=Ready --timeout=10m
```

For size changes, prefer a stopped resize:

1. Confirm a recent stopped-VM backup exists, or run the backup procedure below.
2. Patch `spec.power: Stopped` and wait for the VMI to disappear.
3. Patch `spec.size`.
4. Patch `spec.power: Running`.
5. Wait for `vmi/<name>` to be `Ready`.
6. Confirm `status.restartRequired=false` and SSH login.

Preferred helper for CPU/memory size preset changes:

```bash
nix develop -c env \
  COMPUTEINSTANCE_LIFECYCLE_NAME=debian-12-lan \
  COMPUTEINSTANCE_LIFECYCLE_ACTION=resize \
  COMPUTEINSTANCE_LIFECYCLE_SIZE=medium \
  home-server/scripts/ops/computeinstance-lifecycle.sh
```

`COMPUTEINSTANCE_LIFECYCLE_ROOT_SIZE` can be used for generated root disks
owned by the `ComputeInstance`. It is intentionally rejected for
`storage.existingRootPVC`, because that root PVC is outside the
`ComputeInstance` storage lifecycle and must be resized as a separate storage
change plan.

Do not resize the persistent VM during unrelated platform changes. If
`restartRequired=true` appears after a size or VM template change, plan a
maintenance window and run the planned restart procedure above.

## ComputeInstance Backup Policy

`ComputeInstance.spec.backup` is the VM-level policy record:

```yaml
spec:
  backup:
    enabled: true
    schedule: weekly
    retention: 672h
```

The current implementation surfaces those values in status and applies backup
labels to generated resources:

```text
platform.kanadome.com/computeinstance=<name>
platform.kanadome.com/backup-enabled=true
platform.kanadome.com/backup-schedule=weekly
platform.kanadome.com/backup-retention=672h
```

Velero `Schedule` resources are not generated automatically yet. Operators
should use the policy as an approval and selection input when creating manual
Velero CSI snapshot backups.

## ComputeInstance Backup Automation MVP

The scheduled implementation is a small Kubernetes `CronJob` wrapper around
`home-server/scripts/ops/computeinstance-backup.sh`. Do not replace it with a
custom controller or Crossplane/Kratix workflow until this simple path is no
longer enough. The helper contains the important safety behavior, and the
CronJob keeps the first automation easy to inspect and disable.

GitOps package:

```text
home-server/gitops/platform/services/compute/backup-automation
```

Policy interpretation:

| `spec.backup` | Scheduled Behavior |
| --- | --- |
| `enabled: false` | Never selected. |
| `enabled: true`, `schedule: manual` | Manual helper only; never selected by CronJob. |
| `enabled: true`, `schedule: daily` | Selected by the daily CronJob. |
| `enabled: true`, `schedule: weekly` | Selected by the weekly CronJob. |
| `enabled: true`, `schedule: monthly` | Selected by the monthly CronJob. |
| `retention` | Used as Velero Backup `ttl`. |

Initial target selection is namespace allow-list based. It starts with
`vm-workloads` only. The CronJob lists
`computeinstances.platform.kanadome.com` in that namespace, then filter to:

```text
status.backupEnabled=true
status.backupSchedule=<daily|weekly|monthly>
```

Using status keeps the automation aligned with the effective policy exposed by
the Composition. If status is missing, skip the VM and emit a clear failure so
the operator can fix the `ComputeInstance` rather than silently guessing.

Implemented schedules:

| Cadence | Cron | Time Zone |
| --- | --- | --- |
| daily | `10 18 * * *` | `Asia/Tokyo` |
| weekly | `10 19 * * 0` | `Asia/Tokyo` |
| monthly | `10 20 1 * *` | `Asia/Tokyo` |

The scheduled backup is intentionally a stopped-VM backup. The CronJob may make
the guest unavailable during the backup window. The SSH LoadBalancer Service
stays allocated, but SSH will fail while the VMI is stopped. The helper must
restore the original `spec.power` on failure when it was the component that
stopped the VM. If the VM was already stopped, it should stay stopped.

MVP guardrails:

- `concurrencyPolicy: Forbid` on each CronJob;
- process one VM at a time inside a CronJob run;
- use `startingDeadlineSeconds` so missed jobs do not unexpectedly run far
  outside the maintenance window;
- use namespace allow-list RBAC, not cluster-admin;
- name backups as
  `auto-computeinstance-<schedule>-<namespace>-<name>-<timestamp>`;
- verify `csiVolumeSnapshotsCompleted >= 1` for every created Backup;
- do not run automated restore in the production namespace.

Restore drill automation should be separate. Run it monthly for at least one
representative `ComputeInstance` using the most recent completed automated
backup. The drill restores into a disposable namespace, verifies the restored
root PVC becomes `Bound` for a read-only check Pod, then deletes the restore
namespace. It must not expose the restored VM through the LAN Service.

## ComputeInstance Stopped-VM Backup

For a consistent VM root disk backup, stop the VM before taking a CSI snapshot.
Use this for persistent VMs before destructive changes, resize, disk handoff,
or restore drills.

Velero discovers CSI volumes through backed-up Pods. A stopped KubeVirt VM does
not have a running VMI Pod that references the root PVC, so the helper creates
a temporary read-only Pod named `<computeinstance>-backup-snapshot-source`,
backs it up with the VM resources, verifies that Velero completed at least one
CSI snapshot, and then deletes the helper Pod. Do not rely on a label selector
alone to snapshot a stopped VM root PVC.

Preferred helper:

```bash
nix develop -c env \
  COMPUTEINSTANCE_BACKUP_NAME=debian-12-lan \
  COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED=true \
  home-server/scripts/ops/computeinstance-backup.sh
```

`COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED=true` is only for operator-forced manual
backups. For routine use, set `spec.backup.enabled: true` on the
`ComputeInstance` first.

If you do this by hand instead of using the helper, mirror the helper exactly:
label the root PVC, stop the VMI, create a temporary read-only Pod that mounts
the root PVC, run the Velero Backup, confirm `csiVolumeSnapshotsCompleted >= 1`,
delete the helper Pod, and only then restart the VM.

```bash
NAME=debian-12-lan
NS=vm-workloads
TTL="$(kubectl -n "$NS" get computeinstance "$NAME" -o jsonpath='{.status.backupRetention}')"
BACKUP="manual-computeinstance-${NAME}-$(date +%Y%m%d%H%M%S)"

kubectl -n "$NS" patch computeinstance "$NAME" \
  --type=merge \
  -p '{"spec":{"power":"Stopped"}}'
kubectl -n "$NS" wait "vmi/${NAME}" --for=delete --timeout=10m

kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP}
  namespace: velero
spec:
  storageLocation: r2
  ttl: ${TTL:-168h}
  includedNamespaces:
    - ${NS}
  labelSelector:
    matchLabels:
      platform.kanadome.com/computeinstance: ${NAME}
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

kubectl -n velero wait "backups.velero.io/${BACKUP}" \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=30m

kubectl -n "$NS" patch computeinstance "$NAME" \
  --type=merge \
  -p '{"spec":{"power":"Running"}}'
kubectl -n "$NS" wait "vmi/${NAME}" --for=condition=Ready --timeout=10m
```

Expected:

- the generated VM is stopped before the backup starts;
- Velero reports `Phase: Completed`;
- CSI snapshot count is at least the root PVC;
- the VM starts again and SSH works.

## ComputeInstance Restore Drill

Do not restore directly over `vm-workloads` for drills. Restore into a
disposable namespace and inspect the restored objects and PVC first.
The helper excludes CDI `DataVolume` objects during restore because Velero
restores the root PVC from the CSI snapshot first; restoring the original
DataVolume afterward would try to create the same destination PVC again.

Preferred helper:

```bash
nix develop -c env \
  COMPUTEINSTANCE_RESTORE_BACKUP_NAME=manual-computeinstance-debian-12-lan-YYYYMMDDHHMMSS \
  COMPUTEINSTANCE_RESTORE_NAME=debian-12-lan \
  home-server/scripts/ops/computeinstance-restore-drill.sh
```

```bash
BACKUP=manual-computeinstance-debian-12-lan-YYYYMMDDHHMMSS
RESTORE="${BACKUP}-restore"

kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: ${RESTORE}
  namespace: velero
spec:
  backupName: ${BACKUP}
  includedNamespaces:
    - vm-workloads
  excludedResources:
    - datavolumes.cdi.kubevirt.io
    - pods
    - ciliumendpoints.cilium.io
    - endpoints
    - endpointslices.discovery.k8s.io
  namespaceMapping:
    vm-workloads: vm-workloads-restore
  restorePVs: true
EOF

kubectl -n velero wait "restores.velero.io/${RESTORE}" \
  --for=jsonpath='{.status.phase}'=Completed \
  --timeout=30m
kubectl -n vm-workloads-restore get vm,pvc,secret,svc
```

After validation, delete the restore namespace. A production restore should be
a separate change plan: stop the source VM, confirm the selected backup,
restore the PVC under a new name, then create or patch a `ComputeInstance` with
`storage.existingRootPVC`.

## NixOS Image Path

NixOS is handled as a generated-image workflow because the official NixOS
channel does not provide a stable generic cloud qcow2 URL equivalent to
Ubuntu/Fedora for direct CDI HTTP import.

The source configuration is:

```text
home-server/scripts/build/nixos-26-05-computeinstance.nix
```

It enables cloud-init NoCloud, systemd-networkd, OpenSSH, passwordless sudo for
wheel, and a `/bin/bash` compatibility symlink for the ComputeInstance
cloud-init user.

Build and upload the catalog image. The helper defaults to
`github:NixOS/nixpkgs/nixos-26.05` so the generated guest matches the
`nixos-26.05` ComputeInstance enum:

```bash
nix develop -c home-server/scripts/build/nixos-computeinstance-image-upload.sh
```

Expected:

- `DataVolume/vm-images/nixos-26-05-cloudinit-amd64` reaches `Succeeded`;
- `DataSource/vm-images/nixos-26-05-cloudinit-amd64` exists;
- the source PVC uses `ceph-block` with `volumeMode: Filesystem`.

Then run the disposable smoke test:

```bash
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=nixos-26-05-test \
  COMPUTEINSTANCE_SMOKE_IMAGE=nixos-26.05 \
  COMPUTEINSTANCE_SMOKE_ROOT_SIZE=16Gi \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
```

Expected:

- cloud-init creates the requested SSH user from the SecretRef;
- guest `enp1s0` receives DHCP config from NoCloud/networkd;
- SSH succeeds through the Cilium LoadBalancer IP;
- the generated root PVC clones from
  `DataSource/vm-images/nixos-26-05-cloudinit-amd64`;
- deletion cleans up the disposable VM resources and root PVC.

## Disposable ComputeInstance Smoke Test

Use the ComputeInstance smoke test when changing the ComputeInstance API, Crossplane
Composition, standard VM catalog, Cilium L2 IPAM, or KubeVirt storage behavior.
It creates `ComputeInstance/vm-workloads/debian-12-test`, verifies generated
resources and SSH, deletes the instance request, and confirms the generated
resources and root PVC follow the requested deletion policy.

```bash
nix develop -c home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=debian-12-delete-test \
  COMPUTEINSTANCE_SMOKE_DELETION_POLICY=Delete \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=debian-12-retain-test \
  COMPUTEINSTANCE_SMOKE_DELETION_POLICY=Retain \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=debian-12-lifecycle-test \
  COMPUTEINSTANCE_SMOKE_LIFECYCLE_CHECK=true \
  COMPUTEINSTANCE_SMOKE_LIFECYCLE_RESIZE_SIZE=medium \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=ubuntu-24-04-test \
  COMPUTEINSTANCE_SMOKE_IMAGE=ubuntu-24.04 \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=fedora-44-test \
  COMPUTEINSTANCE_SMOKE_IMAGE=fedora-44 \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
nix develop -c env \
  COMPUTEINSTANCE_SMOKE_NAME=nixos-26-05-test \
  COMPUTEINSTANCE_SMOKE_IMAGE=nixos-26.05 \
  home-server/scripts/smoke/computeinstance-smoke-test.sh
```

Expected:

- `ComputeInstance/debian-12-test` reaches `Ready=True`;
- Crossplane creates ready managed `Object` resources for cloud-init Secret,
  KubeVirt `VirtualMachine`, and SSH `Service`;
- `VirtualMachineInstance/debian-12-test` is `Running` and `Ready`;
- `PVC/debian-12-test-root` is `Bound`;
- `Service/debian-12-test-ssh` receives an IP from `192.168.11.240-249`;
- SSH succeeds through the LoadBalancer IP;
- status exposes `rootPVC`, `diskDeletionPolicy`, `vmReady`, `sshReady`, and
  `restartRequired`, plus `rootDiskSource`, `rootDiskManaged`,
  `rootDiskRetainedOnDelete`, and backup status fields;
- deleting the `ComputeInstance` deletes the generated VM, Service, cloud-init
  Secret, and Crossplane Objects;
- `deletionPolicy: Delete` deletes the generated `DataVolume` and root PVC;
- `deletionPolicy: Retain` leaves the generated `DataVolume` and root PVC
  behind, then the smoke test deletes them as test cleanup.

Latest disk lifecycle verification: 2026-06-09. `debian-12-delete-test`
confirmed generated `DataVolume` and root PVC deletion. `debian-12-retain-test`
confirmed generated `DataVolume` and root PVC retention before smoke cleanup.
`debian-12-existing-test` confirmed an externally created root PVC survives
`ComputeInstance` deletion.

For disposable ComputeInstances, use `deletionPolicy: Delete`. Use
`deletionPolicy: Retain` only when a generated root disk must survive
`ComputeInstance` deletion.

## ComputeInstance Disk Lifecycle Policy

The API deliberately has explicit disk lifecycle modes:

- `spec.storage.root` with `deletionPolicy: Delete`: Crossplane creates a new
  root `DataVolume` and PVC from the catalog and deletes them with the
  `ComputeInstance`. Status reports `rootDiskSource=Generated`,
  `rootDiskManaged=true`, and `rootDiskRetainedOnDelete=false`.
- `spec.storage.root` with `deletionPolicy: Retain`: Crossplane creates a new
  root `DataVolume` and PVC from the catalog and leaves them behind when the
  `ComputeInstance` is deleted. Status reports `rootDiskSource=Generated`,
  `rootDiskManaged=true`, and `rootDiskRetainedOnDelete=true`.
- `spec.storage.existingRootPVC`: Crossplane attaches an existing root PVC.
  The PVC is external to the `ComputeInstance` and is retained when the
  `ComputeInstance` is deleted. Status reports `rootDiskSource=ExistingPVC`,
  `rootDiskManaged=false`, and `rootDiskRetainedOnDelete=true`.

Use `storage.root` with `Delete` for throwaway smoke tests and new disposable
VMs. Use `storage.root` with `Retain` when the platform creates the disk but
the operator wants to keep it after deleting the VM request. Use
`existingRootPVC` only for migrations, recovery, or VMs whose root disk already
exists before the `ComputeInstance`.

Before any destructive VM change, take a stopped-VM snapshot or confirm that the
root PVC is intentionally disposable.

## Existing Root PVC ComputeInstance

`ComputeInstance.spec.storage.existingRootPVC` is for controlled migration or
recovery work. It lets a `ComputeInstance` attach an existing root PVC instead
of creating a new CDI `DataVolume`.

Example:

```yaml
spec:
  storage:
    existingRootPVC: debian-12-lan-root
```

Use this only when the PVC already contains a bootable VM disk and is not being
attached by another running VM. This field changes the generated KubeVirt
`VirtualMachine` shape:

- without `existingRootPVC`, the VM uses `dataVolumeTemplates` and Crossplane
  creates a disposable root PVC;
- with `existingRootPVC`, the VM omits `dataVolumeTemplates` and uses
  `persistentVolumeClaim.claimName`.

For ownership handoff work, first ensure deleting the old request owner cannot
delete the current root PVC. The persistent `debian-12-lan` handoff used this
mechanism before the old API was removed.

Use the dedicated smoke test when changing this behavior:

```bash
nix develop -c home-server/scripts/smoke/computeinstance-existing-root-pvc-smoke-test.sh
```

Expected:

- the script creates a temporary CDI `DataVolume` and root PVC;
- `ComputeInstance` uses `storage.existingRootPVC` to attach that PVC;
- the VM acts as the first consumer so `ceph-block` can bind and populate the
  PVC;
- SSH succeeds through the Cilium LoadBalancer IP;
- deleting the `ComputeInstance` deletes generated VM resources but retains the
  existing root PVC;
- the script then deletes the temporary `DataVolume` and PVC.

## Existing Root PVC Guest Network Recovery

`cloudInitNoCloud.networkData` and the ComputeInstance cloud-init `bootcmd`
configure `enp1s0` with DHCP for newly initialized Debian disks. A migrated
root disk may not reapply cloud-init network data because NoCloud keeps a
stable instance id on disk. In that case the generated VM can be Ready while
the guest NIC is down and SSH times out.

If that happens, stop the `ComputeInstance`, repair the disk offline with
`virtctl guestfs`, then start it again:

```bash
kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Stopped"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan --for=delete --timeout=10m

virtctl guestfs debian-12-lan-root -n vm-workloads --root --vm debian-12-lan
```

Inside the guestfs shell:

```bash
virt-customize -a /disk/disk.img \
  --run-command 'mkdir -p /etc/systemd/network' \
  --write '/etc/systemd/network/10-enp1s0.network:[Match]
Name=enp1s0

[Network]
DHCP=yes
'
exit
```

Start and verify:

```bash
kubectl -n vm-workloads patch computeinstance debian-12-lan \
  --type=merge \
  -p '{"spec":{"power":"Running"}}'
kubectl -n vm-workloads wait vmi/debian-12-lan \
  --for=condition=Ready \
  --timeout=10m

VM_IP="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.lanIP}')"
ssh -i ~/.ssh/id_ed25519 "kanadome@${VM_IP}" \
  'hostname; ip addr show enp1s0; cat /etc/systemd/network/10-enp1s0.network'
```

## Disposable Standard Debian VM

Create a stopped Debian 12 VM from the catalog example. The example VM clones
its root disk from `DataSource/vm-images/debian-12-genericcloud-amd64` and uses
a cloud-init Secret for SSH key injection.

```bash
kubectl apply -f home-server/examples/standard-vm/debian-12-cloudinit.example.yaml
kubectl apply -f home-server/examples/standard-vm/debian-12.yaml
kubectl -n vm-workloads get datavolume,pvc,vm
```

Before starting the VM, replace
`AAAA_REPLACE_WITH_YOUR_PUBLIC_KEY` in
`home-server/examples/standard-vm/debian-12-cloudinit.example.yaml` with the
operator SSH public key. The committed example intentionally contains only a
placeholder. Keep the Secret data key named `userdata`; KubeVirt reads that key
when `cloudInitNoCloud.secretRef` is used.

Start it manually:

```bash
virtctl -n vm-workloads start debian-12-demo
kubectl -n vm-workloads wait vmi/debian-12-demo \
  --for=jsonpath='{.status.phase}'=Running \
  --timeout=5m
kubectl -n vm-workloads wait vmi/debian-12-demo \
  --for=condition=Ready \
  --timeout=5m
kubectl -n vm-workloads get vm,vmi
```

If `virtctl` is unavailable, start and stop by changing `runStrategy`:

```bash
kubectl -n vm-workloads patch vm debian-12-demo \
  --type merge \
  -p '{"spec":{"runStrategy":"Always"}}'

kubectl -n vm-workloads patch vm debian-12-demo \
  --type merge \
  -p '{"spec":{"runStrategy":"Halted"}}'
```

Access SSH with KubeVirt SSH or KubeVirt port-forward:

```bash
virtctl -n vm-workloads ssh validator@vm/debian-12-demo \
  --identity-file ~/.ssh/id_ed25519

virtctl -n vm-workloads port-forward vm/debian-12-demo 2222:22
ssh -p 2222 validator@127.0.0.1
```

Do not use `kubectl port-forward svc/debian-12-demo-ssh 2222:22` for the
masquerade VM path. Kubernetes port-forward connects to `localhost:22` inside
the virt-launcher Pod network namespace, not to the guest VM SSH service.

NodePort access is kept as a fallback LAN exposure example:

```bash
kubectl apply -f home-server/examples/standard-vm/debian-12-nodeport.yaml
ssh -p 30222 validator@<node-lan-ip>
```

Change `nodePort: 30222` before applying if that port is already used.

Cilium LoadBalancer IPAM and L2 announcement canary examples are tracked in:

```text
home-server/examples/cilium-lb-ipam-l2
```

The 2026-06-08 canary verified VM SSH through Cilium LB IPAM and L2
announcements with `192.168.11.240`. Cilium L2 is now the permanent LAN
exposure baseline. Cilium uses kube-proxy replacement and Talos KubePrism:

```yaml
k8sServiceHost: localhost
k8sServicePort: 7445
```

Check the current Cilium canary readiness:

```bash
home-server/scripts/smoke/cilium-l2-vm-canary.sh check
```

Expected after migration:

- `kube-proxy-replacement=true`;
- `enable-l2-announcements=true`;
- `enable-lb-ipam=true`;
- `kube-proxy-daemonset=absent`.

For a disposable canary, use an address from the reserved VM LAN range that is
not assigned to a persistent VM only when the canary reuses the production
`vm-lan` pool. The current helper script creates a temporary pool, so use an
address outside the production pool:

```bash
export CILIUM_L2_CANARY_IP=192.168.11.239
home-server/scripts/smoke/cilium-l2-vm-canary.sh apply
home-server/scripts/smoke/cilium-l2-vm-canary.sh ssh
home-server/scripts/smoke/cilium-l2-vm-canary.sh delete
```

Check restart behavior and root disk persistence:

```bash
virtctl -n vm-workloads ssh validator@vm/debian-12-demo \
  --identity-file ~/.ssh/id_ed25519 \
  --command "sudo sh -c 'echo standard-vm-mvp > /var/tmp/standard-vm-mvp'"

virtctl -n vm-workloads stop debian-12-demo
kubectl -n vm-workloads wait vmi/debian-12-demo --for=delete --timeout=5m

virtctl -n vm-workloads start debian-12-demo
kubectl -n vm-workloads wait vmi/debian-12-demo \
  --for=condition=Ready \
  --timeout=5m

virtctl -n vm-workloads ssh validator@vm/debian-12-demo \
  --identity-file ~/.ssh/id_ed25519 \
  --command "test \"\$(cat /var/tmp/standard-vm-mvp)\" = standard-vm-mvp"
```

Stop it before snapshots or before deleting the namespace:

```bash
virtctl -n vm-workloads stop debian-12-demo
kubectl -n vm-workloads wait vmi/debian-12-demo --for=delete --timeout=5m
kubectl delete -f home-server/examples/standard-vm/debian-12-nodeport.yaml \
  --ignore-not-found=true
kubectl delete namespace vm-workloads --wait=true
```

For a disposable end-to-end check, run:

```bash
home-server/scripts/smoke/standard-vm-smoke-test.sh
```

The smoke test generates a temporary SSH key, applies the image catalog, clones
a Debian root disk, boots a VM, verifies SSH through `virtctl ssh` and
NodePort, stops and starts the VM again, checks root disk persistence through
both paths, and deletes its smoke namespace.

When creating new standard VM manifests:

- clone root disks with `dataVolumeTemplates[].spec.sourceRef` from
  `DataSource/vm-images/debian-12-genericcloud-amd64`;
- grant the target namespace ServiceAccount clone access in `vm-images` when
  cloning into a namespace other than `vm-workloads`; this includes source
  reads and `create` on `datavolumes/source`;
- set VM root disk storage to `storageClassName: ceph-block` and
  `volumeMode: Filesystem`;
- use `runStrategy: Manual` unless the VM should always run;
- put SSH keys in a cloud-init Secret referenced by `cloudInitNoCloud.secretRef`;
- add an SSH `Service` that selects `kubevirt.io/domain: <vm-name>`;
- set a unique, stable `interfaces[].macAddress`; Debian cloud-init validation
  showed that changing the MAC across stop/start can leave the guest NIC down;
- use `VirtualMachineClusterInstancetype` names for size selection instead of
  hardcoding CPU and memory in every VM.

## Kata Runtime Health

```bash
talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 get extensions
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- every node reports `kata-containers 3.26.0`;
- `RuntimeClass/kata` exists;
- every node advertises KubeVirt `kvm`, `tun`, and `vhost-net` devices.

## Kata Smoke Test

```bash
kubectl create namespace kata-smoke
kubectl -n kata-smoke apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: kata-smoke
spec:
  runtimeClassName: kata
  restartPolicy: Never
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: smoke
      image: busybox:1.36.1
      command: ["sh", "-c", "echo kata-smoke-ok; uname -a; sleep 10"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        runAsUser: 65532
        runAsGroup: 65532
        capabilities:
          drop: ["ALL"]
      resources:
        requests:
          cpu: 10m
          memory: 64Mi
EOF

kubectl -n kata-smoke wait pod/kata-smoke --for=condition=Ready --timeout=3m
kubectl -n kata-smoke logs kata-smoke
kubectl delete namespace kata-smoke --wait=true
```

Expected output includes `kata-smoke-ok`.

## VM Disk Snapshot Backup

Stop the VM first:

```bash
virtctl -n <vm-namespace> stop <vm-name>
kubectl -n <vm-namespace> wait vmi/<vm-name> --for=delete --timeout=5m
```

If `virtctl` is not available:

```bash
kubectl -n <vm-namespace> patch vm <vm-name> --type merge -p '{"spec":{"running":false}}'
```

Then run a Velero backup with:

```yaml
snapshotVolumes: true
defaultVolumesToFsBackup: false
```

Restore into a separate namespace first, inspect the PVCs, and only then start
the restored VM. Use `velero-restore-drill.md` for the disposable stopped-VM
drill.

## Updating Vendored Manifests

KubeVirt and CDI upstream manifests are vendored into Git so Flux can apply
them without fetching remote YAML during reconciliation.

When updating, record the source version and regenerate these directories:

- `gitops/infrastructure/virtualization/kubevirt/operator`
- `gitops/infrastructure/virtualization/kubevirt/instance`
- `gitops/infrastructure/virtualization/cdi/operator`
- `gitops/infrastructure/virtualization/cdi/instance`
- `gitops/infrastructure/virtualization/kubevirt-manager`

Validate the rendered manifests:

```bash
kubectl kustomize home-server/gitops/infrastructure/virtualization/kubevirt/operator >/dev/null
kubectl kustomize home-server/gitops/infrastructure/virtualization/kubevirt/instance >/dev/null
kubectl kustomize home-server/gitops/infrastructure/virtualization/cdi/operator >/dev/null
kubectl kustomize home-server/gitops/infrastructure/virtualization/cdi/instance >/dev/null
kubectl kustomize home-server/gitops/infrastructure/virtualization/kubevirt-manager >/dev/null
```

Reconcile and verify:

```bash
flux -n flux-system reconcile kustomization kubevirt-operator --with-source
flux -n flux-system reconcile kustomization cdi-operator --with-source
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n cdi get cdi cdi
```
