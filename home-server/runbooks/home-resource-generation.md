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

## Workflow

Workflow:

```text
.github/workflows/create-home-resource.yaml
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

