# Port.io GitOps Portal Evaluation

This document records the current idea for using Port.io as a GUI layer for
GitOps-managed home infrastructure.

## Goal

Provide a GUI where infrastructure can be requested without bypassing GitOps.

The desired flow is:

```text
Port.io UI
  -> self-service action
  -> GitHub Actions
  -> render Kubernetes YAML
  -> open GitHub pull request
  -> review and merge
  -> Flux / Argo CD sync
  -> Kubernetes resources are created
```

Git remains the source of truth. Port should not directly apply resources to the
cluster for normal provisioning flows.

## Why Port Fits

Port provides:

- Custom blueprints for modeling resources such as VMs and applications.
- A software catalog for tracking created resources.
- Self-service actions with typed user inputs.
- GitHub workflow backends for actions.
- Approval and RBAC guardrails for actions.
- Terraform/API support for managing Port configuration itself.

This maps well to a home GitOps portal where the UI creates pull requests
instead of mutating Kubernetes directly.

## Proposed First Blueprint

Start with a `HomeVM` blueprint.

Suggested properties:

| Property | Type | Notes |
| --- | --- | --- |
| `vmName` | string | Kubernetes-safe VM name. |
| `instanceProfile` | enum | Example: `ubuntu`, `alpine`, `fedora`. |
| `instanceType` | enum | Example: `u1.medium`. |
| `diskSize` | string | Example: `30Gi`. |
| `networkMode` | enum | `private-ssh`, `private-http`, `public-http`, `none`. |
| `sshPublicKey` | string | Public key only. Never private keys. |
| `tailscaleHostname` | string | Used for private SSH. |
| `httpPort` | number | Used for HTTP modes. |
| `internalHost` | string | Example: `dev.internal.kanadome.com`. |
| `publicHost` | string | Example: `dev.kanadome.com`. |

## Proposed Actions

### Create Private SSH VM

Inputs:

- VM name
- instance profile
- instance type
- disk size
- SSH public key
- Tailscale hostname

Generated resources:

- `VMDisk`
- `VMInstance`
- `Service` with `loadBalancerClass: tailscale`

Result:

```text
ssh ubuntu@<tailscale-hostname>.taild5011b.ts.net
```

### Create Private HTTP VM

Inputs:

- VM name
- instance profile
- instance type
- disk size
- SSH public key
- HTTP port
- internal hostname

Generated resources:

- `VMDisk`
- `VMInstance`
- Kubernetes `Service`
- Traefik `IngressRoute`

Result:

```text
https://<name>.internal.kanadome.com
```

Traffic path:

```text
Tailscale
  -> Traefik websecure
  -> VM Service
  -> VM HTTP port
```

### Create Public HTTP VM

Inputs:

- VM name
- instance profile
- instance type
- disk size
- SSH public key
- HTTP port
- public hostname

Generated resources:

- `VMDisk`
- `VMInstance`
- Kubernetes `Service`
- Kubernetes `Ingress`

Result:

```text
https://<name>.kanadome.com
```

Traffic path:

```text
Cloudflare
  -> Cloudflare Tunnel
  -> cloudflared
  -> Traefik web
  -> VM Service
  -> VM HTTP port
```

## GitHub Actions Backend

Port action should trigger a GitHub workflow using `workflow_dispatch`.

Recommended workflow responsibilities:

1. Validate inputs.
2. Render YAML from templates.
3. Run YAML validation.
4. Create a branch.
5. Commit generated manifests under `home-server/apps/vm/`.
6. Open a pull request.
7. Report action status back to Port.

Because GitHub workflow inputs are limited, pass a single JSON input when the
form grows beyond simple fields.

## Repository Layout

Candidate layout:

```text
home-server/apps/vm/
  templates/
    vm-private-ssh.yaml
    vm-private-http.yaml
    vm-public-http.yaml
  generated/
    dev-ubuntu-01.yaml
```

The generated directory should be included by Kustomize only after the workflow
and review process are ready.

## Guardrails

Recommended initial guardrails:

- Never accept private keys in Port inputs.
- Store only public SSH keys in Git.
- Require approval for `public-http`.
- Require approval for large instance types.
- Restrict public hostnames to `*.kanadome.com`.
- Restrict private hostnames to `*.internal.kanadome.com`.
- Keep all cluster secrets in SOPS or Kubernetes Secret workflows, not Port
  plain text fields.
- Prefer pull requests over direct commits.

## Pros

- GUI-driven provisioning without bypassing GitOps.
- Git remains the source of truth.
- Pull requests provide review, history, and rollback.
- Cozystack internals do not need to be patched.
- Port can model resources in a catalog and provide self-service forms.
- The approach can start small with only VM creation.

## Cons

- Port is SaaS, not fully self-hosted for normal usage.
- GitHub Actions workflows need to be built and maintained.
- Port is separate from the Cozystack dashboard.
- Some status synchronization back into Port requires additional integration.
- Free plan limits should be watched if usage grows.

## Recommended PoC

Do not start by replacing Cozystack UI.

Recommended order:

1. Create GitOps VM templates manually.
2. Create one VM from a template through a pull request.
3. Add a GitHub Actions workflow that renders a private SSH VM manifest.
4. Add a Port `HomeVM` blueprint.
5. Add a Port `Create Private SSH VM` self-service action.
6. Confirm the action opens a pull request.
7. Merge the PR and verify Flux / Argo CD creates the VM.
8. Add private HTTP and public HTTP modes later.

## Current Decision

This is only an evaluation note. No Port.io integration has been installed or
configured yet.
