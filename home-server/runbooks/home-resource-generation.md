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
| `Create private SSH VM` | Create a VM with private SSH through Tailscale. |
| `Create private HTTP VM` | Create a VM with private HTTPS through Tailscale and Traefik. |
| `Create public HTTP VM` | Create a VM with public HTTPS through Cloudflare Tunnel and Traefik. |
| `Delete VM` | Delete a generated VM manifest through a pull request. |

Each workflow shows only the fields needed for that resource type.

There is also an advanced workflow that exposes all options in one form:

```text
Create home resource (advanced)
```

Use the specific workflows for normal operation.

## Workflows

Advanced workflow:

```text
.github/workflows/create-home-resource.yaml
```

Specific UI workflows:

```text
.github/workflows/create-vm-private-ssh.yaml
.github/workflows/create-vm-private-http.yaml
.github/workflows/create-vm-public-http.yaml
.github/workflows/delete-vm.yaml
```

Shared implementation:

```text
.github/actions/create-home-resource/action.yaml
.github/actions/delete-home-vm/action.yaml
home-server/scripts/render-home-resource.sh
home-server/scripts/delete-home-vm-resource.sh
```

Supported resource kinds:

| Kind | Output |
| --- | --- |
| `vm-private-ssh` | `VMDisk`, `VMInstance`, Tailscale `Service` |
| `vm-private-http` | `VMDisk`, `VMInstance`, `Service`, Traefik `IngressRoute` |
| `vm-public-http` | `VMDisk`, `VMInstance`, `Service`, Kubernetes `Ingress` |

Kairos immutable VMs are intentionally not part of this workflow yet. They use
direct KubeVirt manifests instead of Cozystack `VMInstance` because they need
explicit UEFI and Secure Boot settings. See:

```text
home-server/runbooks/kairos-kubevirt-vm.md
home-server/apps/vm/templates/kairos-kubevirt-private-ssh.yaml
```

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

## Delete VM

Use the `Delete VM` workflow to remove a VM through GitOps.

Inputs:

| Input | Example | Notes |
| --- | --- | --- |
| `name` | `test-vm-01` | VM name without suffixes. |
| `namespace` | `tenant-root` | Namespace where the VM was generated. |
| `delete_disk` | `true` | Required acknowledgement. |

The current generated VM manifest contains the VM and its root disk, so deletion
removes both.

Delete flow:

```text
Delete VM workflow
  -> remove home-server/apps/vm/generated/<name>.yaml
  -> update home-server/apps/vm/kustomization.yaml
  -> open pull request
  -> review and merge
  -> Argo CD removes the VM resources
```

## UI Integration Later

Backstage, Port, or a custom portal should call this workflow instead of applying
resources directly.

The UI should be treated as an input frontend. Git remains the source of truth.
