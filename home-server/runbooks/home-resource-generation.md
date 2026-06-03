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
| `Create Knative public app` | Create a public Knative service. |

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
.github/workflows/create-knative-public-app.yaml
```

Shared implementation:

```text
.github/actions/create-home-resource/action.yaml
home-server/scripts/render-home-resource.sh
```

Supported resource kinds:

| Kind | Output |
| --- | --- |
| `vm-private-ssh` | `VMDisk`, `VMInstance`, Tailscale `Service` |
| `vm-private-http` | `VMDisk`, `VMInstance`, `Service`, Traefik `IngressRoute` |
| `vm-public-http` | `VMDisk`, `VMInstance`, `Service`, Kubernetes `Ingress` |
| `knative-public` | Knative `Service` |

## Generated Paths

VM manifests are generated under:

```text
home-server/apps/vm/generated/
```

Knative manifests are generated under:

```text
home-server/apps/networking/generated/
```

The workflow also updates the relevant `kustomization.yaml` so the generated
manifest becomes GitOps-managed after the pull request is merged.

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

Knative public service:

```text
<service>-<namespace>.kanadome.com
```

The apex domain `kanadome.com` is reserved and should not be used for generated
apps.

## Review Checklist

Before merging generated pull requests, check:

- `kanadome.com/exposure` matches the requested mode.
- `kanadome.com/owner`, `purpose`, and `expires-at` are set.
- Public hosts are really intended to be public.
- Private hosts use `.internal.kanadome.com`.
- VM `instanceType` and `diskSize` are reasonable.
- SSH keys are public keys only.
- Knative `min-scale`, `max-scale`, and `containerConcurrency` are appropriate.

## UI Integration Later

Backstage, Port, or a custom portal should call this workflow instead of applying
resources directly.

The UI should be treated as an input frontend. Git remains the source of truth.
