# Home Resource Generation

This runbook describes the UI-independent provisioning flow for home-server
resources.

The goal is to make the backend safe before adding a UI such as Backstage, Port,
or a custom portal.

## Flow

```text
GitHub Actions workflow_dispatch
  -> validate inputs
  -> generate Kubernetes YAML
  -> update Kustomization
  -> open pull request
  -> review and merge
  -> Argo CD / Flux sync
  -> Kubernetes resources are created
```

The workflow does not apply resources directly to the cluster.

## Simple GitHub Actions UI

GitHub Actions is used as the first simple UI. Open:

```text
GitHub -> my-cozystack -> Actions
```

Then choose one of these workflow buttons:

| Workflow | Purpose |
| --- | --- |
| `Create Kairos private SSH VM` | Create an immutable Kairos VM with direct KubeVirt resources and Tailscale SSH. |
| `Build Kairos image` | Build a Kairos qcow2 image and upload it to Garage. |
| `Promote Kairos image` | Change a Kairos catalog entry channel and retention through a pull request. |
| `Prune Kairos images` | Dry-run or delete expired Garage image objects from catalog metadata. |
| `Delete Kairos VM` | Delete a generated Kairos VM manifest through a pull request. |
| `Cleanup deleted VM live resources` | Verify or remove live VM resources that remain after a delete PR is merged. |

Each workflow shows only the fields needed for that resource type.

The old Cozystack `Create private SSH VM`, `Create private HTTP VM`, and
`Create public HTTP VM` workflow buttons have been removed. They generated
Cozystack `VMDisk` / `VMInstance` resources and are not aligned with the
current migration policy. New VM work should use direct KubeVirt manifests.

## Workflows

Specific UI workflows:

```text
.github/workflows/create-kairos-private-ssh-vm.yaml
.github/workflows/build-kairos-image.yaml
.github/workflows/promote-kairos-image.yaml
.github/workflows/prune-kairos-images.yaml
.github/workflows/delete-kairos-vm.yaml
.github/workflows/cleanup-deleted-vm.yaml
```

Shared implementation:

```text
.github/actions/create-kairos-vm/action.yaml
.github/actions/delete-home-vm/action.yaml
home-server/scripts/render-kairos-vm.sh
home-server/scripts/delete-home-vm-resource.sh
home-server/scripts/cleanup-deleted-vm-live-resources.sh
```

Supported resource kinds:

| Kind | Output |
| --- | --- |
| `kairos-private-ssh` | `Secret`, `DataVolume`, `VirtualMachine`, Tailscale `Service` |

Legacy Cozystack VM creation scripts and templates have been removed so new VM
work cannot accidentally create Cozystack `VMDisk` / `VMInstance` resources.
Cleanup scripts now target direct KubeVirt VM resources only. Legacy Cozystack
VM resources should not be created by the current workflows.

Kairos immutable VMs use direct KubeVirt manifests instead of Cozystack
`VMInstance` because they need explicit UEFI and Secure Boot settings. See:

```text
home-server/runbooks/kairos-kubevirt-vm.md
home-server/apps/vm/templates/kairos-kubevirt-private-ssh.yaml
```

## Build Kairos Image

Use `Build Kairos image` before creating new Kairos VMs.

Required GitHub repository secrets:

| Secret | Purpose |
| --- | --- |
| `GARAGE_KAIROS_ACCESS_KEY_ID` | S3 access key with write access to the `kairos-images` bucket. |
| `GARAGE_KAIROS_SECRET_ACCESS_KEY` | S3 secret key for the same Garage key. |

The workflow does this:

```text
AuroraBoot
  -> raw disk
  -> qemu-img qcow2 conversion
  -> SHA256SUMS
  -> upload to Garage
  -> open PR with image catalog entry, channel, and retention metadata
```

The qcow2 object is stored in Garage only. The GitHub workflow artifact keeps
`SHA256SUMS` for quick inspection, but does not upload the qcow2 again.

Default build location:

```text
Kubernetes self-hosted GitHub Actions runner
```

Fallback build location:

```text
GitHub-hosted runner
```

With a K8s-hosted runner, the same `Build Kairos image` button can stay in
GitHub Actions, while the build pod uploads directly to Garage through the
internal Service URL:

```text
http://garage.garage:3900
```

This keeps the current review flow while removing Cloudflare from the image
build/upload path. Do not move this to general-purpose cluster nodes without
isolation; AuroraBoot builds should run in a dedicated builder namespace and,
ideally, on dedicated nodes.

The workflow supports both locations:

| Input | GitHub-hosted value | K8s self-hosted value |
| --- | --- | --- |
| `run_location` | `github-hosted` | `k8s-self-hosted` |
| `runner_label` | `ubuntu-latest` | label for the in-cluster self-hosted runner |
| `garage_endpoint_url` | `auto` or `https://garage.kanadome.com` | `auto` or `http://garage.garage:3900` |

When `run_location=k8s-self-hosted` and `garage_endpoint_url=auto`, the workflow
uploads to Garage through the internal Service URL. The catalog still records
the public Garage URL separately for operator inspection.

Current in-cluster runner scale set:

```text
runner_label: kairos-k8s
namespace:    actions-runner
controller:   actions-runner-system
```

The `kairos-k8s` runner pod is privileged and the workflow starts `dockerd`
inside the runner before AuroraBoot runs. ARC `containerMode: dind` is avoided
because it creates a sidecar-style init container that was rejected by this
cluster's Kubernetes API during validation.

Default output URL shape:

```text
https://garage.kanadome.com/kairos-images/kairos/<image-name>/<image-version>/<image-name>-<image-version>.qcow2
```

Default DataVolume import URL shape:

```text
http://garage.garage:3900/kairos-images/kairos/<image-name>/<image-version>/<image-name>-<image-version>.qcow2
```

The catalog PR records the object key, public URL, internal import URL, SHA256,
size, base container image, disk sizing, `channel`, and
`retention.deleteAfter`. Merge that PR before using the new version for VM
creation.

Recommended image channels:

| Channel | Suggested retention | Use |
| --- | --- | --- |
| `stable` | `0` | Standard images that should not expire automatically. |
| `candidate` | `180` | New images being validated. |
| `experimental` | `30` | PoC images or short-lived testing. |

Image artifact rules:

- every image version gets a qcow2 object and a sibling `SHA256SUMS`;
- do not point VM manifests at `latest.qcow2`;
- use immutable `image_version` values such as `24.04-v3.7.2-k8s-internal.6`;
- the scheduled `Prune Kairos images` workflow deletes expired Garage objects
  and opens a PR removing the matching catalog entries;
- run `Prune Kairos images` with `dry_run=true` before manual deletion.

Use `Promote Kairos image` after a candidate image has been validated. It opens
a catalog PR that changes only lifecycle metadata:

```text
channel: stable | candidate | experimental
retention.days
retention.deleteAfter
```

Promotion does not copy or rewrite Garage objects. The object path remains
immutable; only the catalog's operational status changes.

## Create Kairos Private SSH VM

Use `Create Kairos private SSH VM` after an image version exists in Garage.

Inputs:

| Input | Example | Notes |
| --- | --- | --- |
| `name` | `kairos-dev-01` | Kubernetes-safe VM name. |
| `namespace` | `vm` | VM namespace. Existing legacy VMs may still live in `tenant-root`. |
| `owner` | `keita` | Owner label. |
| `purpose` | `devbox` | Purpose label. |
| `expires_at` | `2026-06-30` | Required lifecycle label. |
| `ssh_public_key` | `ssh-ed25519 ...` | Public key only. |
| `image_name` | `ubuntu` | Garage image family. |
| `image_version` | `24.04-v3.7.2-k8s-internal.6` | Version under the image family. Must exist in the catalog. |
| `image_object_key` | `kairos/ubuntu/...` | Optional override. Leave blank for catalog resolution. |
| `image_url` | `https://garage...qcow2` | Optional public Garage URL override. Leave blank for catalog resolution. |
| `image_internal_import_url` | `http://garage...qcow2` | Optional DataVolume import URL override. Leave blank for catalog resolution. |
| `cpu_cores` | `2` | Explicit KubeVirt CPU cores. |
| `memory` | `2Gi` | Explicit memory request. |
| `disk_size` | `20Gi` | DataVolume/PVC size. Must fit the image and leave writable space for updates. |
| `storage_class` | `replicated` | DataVolume StorageClass. Use `ceph-block` only for Rook/Ceph PoC or after Ceph cutover approval. |
| `tailscale_hostname` | `kairos-dev-01` | Defaults to `name`. |
| `backup_enabled` | `false` | Lifecycle label only for now. |
| `run_strategy` | `Always` | KubeVirt run strategy. |

Generated resources:

```text
Secret: SSH public key
Secret: cloud-init user data
DataVolume: Garage S3 -> PVC
VirtualMachine: KubeVirt direct VM
Service: Tailscale LoadBalancer for SSH
```

The generated PR includes the resolved public Garage URL, internal DataVolume
import URL, and SHA256 checksum. The generated manifest also records the image
object key, both URLs, SHA256, and catalog path as annotations on the VM
resources.

As of 2026-06-05 this flow was validated in the dedicated `vm` namespace with
`kairos-vm-01`:

```text
Namespace:            vm
DataVolume import URL: http://garage.garage:3900/...
DataVolume phase:      Succeeded 100%
VM status:             Running / Ready
Boot state:            active_boot
Persistent state:      COS_PERSISTENT mounted
SSH:                   kairos@kairos-vm-01.taild5011b.ts.net
```

As of 2026-06-06 the same direct KubeVirt/DataVolume path was also smoke-tested
against the Rook/Ceph PoC `ceph-block` StorageClass:

```text
DataVolume class:      ceph-block
DataVolume phase:      Succeeded 100%
Temporary VM status:   Running / Ready
```

This proves the KubeVirt direct + Ceph RBD path works, but the current
Rook/Ceph cluster is still a PVC-backed PoC layered on LINSTOR. Keep
`storage_class=replicated` for ordinary current-cluster VMs unless the test is
explicitly part of the Rook/Ceph migration track.

New Kairos VM workflows default to the dedicated `vm` namespace. The old
`tenant-root/kairos-internal-01` validation VM was replaced by
`vm/kairos-vm-01` and should not be used for new validation.

As of 2026-06-04, do not auto-reboot from generated cloud-init to normalize
`recovery_boot`. A real lifecycle test showed that rebooting during the first
boot stage can leave the VM running without SSH. Keep the first boot reachable,
then normalize manually if the guest reports `boot: recovery_boot`:

```bash
HOST=<name>.taild5011b.ts.net \
  SSH_KEY=~/.ssh/id_ed25519 \
  bash home-server/scripts/normalize-kairos-first-boot.sh
```

This script selects the normal Kairos `cos` boot entry, requests a reboot, and
removes the old local SSH host key for that hostname.

## Generated Paths

VM manifests are generated under:

```text
home-server/apps/vm/generated/
```

The workflow also updates `home-server/apps/vm/kustomization.yaml` so the
generated manifest becomes GitOps-managed after the pull request is merged.

## Required Labels

Generated resources include these labels:

```yaml
kanadome.com/managed-by: home-platform
kanadome.com/owner: <owner>
kanadome.com/purpose: <purpose>
kanadome.com/expires-at: <yyyy-mm-dd>
kanadome.com/exposure: <exposure>
```

These labels are the base for later catalog, expiration, and exposure reporting.

## Hostname Rules

Public VM HTTP:

```text
<name>.kanadome.com
```

Private VM HTTP:

```text
<name>.internal.kanadome.com
```

Kairos private SSH VM:

```text
<name>.taild5011b.ts.net
```

Recommended VM naming:

```text
<workload>-<purpose>-<number>
```

Examples:

```text
kairos-dev-01
kairos-lab-01
ubuntu-web-01
```

Use short lowercase names because they become Kubernetes resource names and, for
private SSH VMs, Tailscale hostnames.

The apex domain `kanadome.com` is reserved and should not be used for generated
apps.

## Review Checklist

Before merging generated pull requests, check:

- `kanadome.com/exposure` matches the requested mode.
- `kanadome.com/owner`, `purpose`, and `expires-at` are set.
- `expires_at` uses `YYYY-MM-DD`, for example `2026-06-10`.
- Public hosts are really intended to be public.
- Private hosts use `.internal.kanadome.com`.
- VM `instanceType` and `diskSize` are reasonable.
- SSH keys are public keys only.
- Kairos VMs reference an existing Garage image version.

## Delete VM

Use the `Delete Kairos VM` workflow to remove a generated direct KubeVirt VM
through GitOps. The old generic `Delete VM` workflow was removed to avoid
presenting `tenant-root` legacy cleanup as the default path.

Inputs:

| Input | Example | Notes |
| --- | --- | --- |
| `name` | `test-vm-01` | VM name without suffixes. |
| `namespace` | `vm` | Namespace where the direct KubeVirt VM was generated. |
| `delete_disk` | `true` | Required acknowledgement. |

The current generated VM manifest contains the VM and its root disk, so deletion
removes both.

Delete flow:

```text
Delete Kairos VM workflow
  -> remove home-server/apps/vm/generated/<name>.yaml
  -> add home-server/apps/vm/generated/cleanup-<name>.yaml
  -> update home-server/apps/vm/kustomization.yaml
  -> open pull request
  -> review and merge
  -> Argo CD reconciles the app
  -> Argo CD PostSync cleanup Job runs inside the target VM namespace
  -> Remove VM cleanup hook workflow opens a follow-up PR
  -> merge the follow-up PR after confirming no live VM resources remain
```

The VM Argo CD app has pruning enabled, but some resources can remain as
orphaned live resources after a manifest is removed from Git. The primary
cleanup path is now an in-cluster Argo CD hook Job:

```text
cleanup-<name> Job
  -> ServiceAccount: home-vm-cleanup
  -> Role: delete DataVolume / VM / VMI / Service / Secret / IngressRoute / Ingress in the target namespace
  -> CiliumNetworkPolicy: allow cleanup pods to reach the Kubernetes API
```

This avoids relying on GitHub-hosted runners reaching the private Kubernetes API
server. The VM namespace has default egress-restricting Cilium policies, so the
cleanup Job gets an explicit ordinary Kubernetes/Cilium API egress policy instead
of a Cozystack-specific policy label.

The `Remove VM cleanup hook` workflow removes the generated cleanup hook file
from Git after a delete PR is merged. It opens a follow-up PR instead of
modifying `main` directly. Review that PR only after Argo CD has synced the
delete PR and the cleanup Job has removed residual live resources.

The secondary external cleanup workflow remains available for manual checks or
future self-hosted runner use:

```text
delete PR merge
  -> Argo CD sync
  -> Cleanup deleted VM live resources workflow
  -> residual DataVolume / VM / VMI / Service / Secret cleanup
```

The automatic cleanup workflow uses the repository secret:

```text
HOME_CLUSTER_KUBECONFIG_B64
```

The value should be a base64-encoded kubeconfig that can reach the home cluster.
The current kubeconfig points at the private API server:

```text
https://192.168.11.10:6443
```

That address is not reachable from a normal GitHub-hosted runner. For automatic
cleanup, configure a GitHub Actions self-hosted runner inside the home network
and set this repository variable:

```text
HOME_CLUSTER_RUNNER_LABEL=<self-hosted runner label>
```

If the secret is not configured, or the selected runner cannot reach the API
server, the workflow skips cluster cleanup and emits a warning. In that case,
run locally:

```bash
NAME=<vm-name> NAMESPACE=vm DRY_RUN=true \
  KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \
  bash home-server/scripts/cleanup-deleted-vm-live-resources.sh

NAME=<vm-name> NAMESPACE=vm DRY_RUN=false \
  KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \
  bash home-server/scripts/cleanup-deleted-vm-live-resources.sh
```

The cleanup script covers the direct KubeVirt VM path:

```text
  Secret
  DataVolume
  VirtualMachine
  VirtualMachineInstance
  Tailscale Service
```

## UI Integration Later

Backstage, Port, or a custom portal should call this workflow instead of applying
resources directly.

The UI should be treated as an input frontend. Git remains the source of truth.
