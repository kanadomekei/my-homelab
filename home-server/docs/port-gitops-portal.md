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
- Traefik `IngressRoute`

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
    kairos-kubevirt-private-ssh.yaml
    legacy-cozystack/
      vm-private-ssh.yaml
      vm-private-http.yaml
      vm-public-http.yaml
  generated/
    dev-ubuntu-01.yaml
```

New VM templates should be direct KubeVirt resources. The Cozystack templates
are retained only as legacy references while the current cluster is still being
migrated.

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

## Crossplane Option

Port can also be combined with Crossplane.

In this model, Port still provides the GUI and GitHub Actions still opens pull
requests, but the pull request contains a small platform-level resource instead
of all generated Kubernetes resources.

Example flow:

```text
Port.io UI
  -> self-service action
  -> GitHub Actions
  -> render HomeVM YAML
  -> open GitHub pull request
  -> review and merge
  -> Flux / Argo CD sync
  -> Crossplane reconciles HomeVM
  -> Cozystack / Kubernetes resources are created
```

Example `HomeVM` resource:

```yaml
apiVersion: infra.kanadome.com/v1alpha1
kind: HomeVM
metadata:
  name: dev-vm-01
  namespace: tenant-root
spec:
  exposure: private-http
  host: dev-vm-01.internal.kanadome.com
  instanceProfile: ubuntu
  instanceType: u1.medium
  diskSize: 30Gi
  httpPort: 8080
```

Crossplane would own the translation from this small API into the actual
resources:

```text
HomeVM
  -> VMDisk
  -> VMInstance
  -> Service
  -> IngressRoute or Ingress
  -> optional NetworkPolicy
```

This keeps GitOps intact while moving the detailed resource-generation logic out
of GitHub Actions templates and into Crossplane compositions.

## Port PR Mode vs Crossplane Mode

### Port + GitHub PR + GitOps

In the simpler model, GitHub Actions renders the full resource set.

```text
Port
  -> GitHub Actions
  -> VMDisk / VMInstance / Service / Ingress YAML
  -> PR
  -> GitOps
```

Pros:

- Easier to introduce.
- Easier to debug.
- No new controller is required.
- Pull request diff shows every concrete Kubernetes resource.
- Fits the current home-server repository structure well.

Cons:

- GitHub Actions templates grow as more resource types are added.
- Reusable platform behavior is spread across templates and scripts.
- The user-facing API is not a first-class Kubernetes API.

### Port + Crossplane + GitOps

In the Crossplane model, GitHub Actions renders only a high-level resource such
as `HomeVM`.

```text
Port
  -> GitHub Actions
  -> HomeVM YAML
  -> PR
  -> GitOps
  -> Crossplane
  -> VMDisk / VMInstance / Service / Ingress YAML
```

Pros:

- Provides a cleaner private-cloud API.
- Keeps pull requests short and user-focused.
- Centralizes platform behavior in Crossplane compositions.
- Makes it easier to add multiple frontends later, such as Port, CLI, or direct
  YAML.
- Better long-term fit if the platform grows beyond a few templates.

Cons:

- Adds Crossplane as another control-plane component.
- Debugging requires understanding Crossplane reconciliation.
- Composition authoring and testing adds operational complexity.
- Concrete generated resources are less obvious from the initial PR diff.

## Recommended Direction

Use a phased approach:

1. Start with `Port + GitHub PR + GitOps`.
2. Keep the generated resources explicit while the VM and app patterns are still
   changing.
3. Once the patterns stabilize, introduce Crossplane for the most repeated
   abstractions.
4. Keep Port as the GUI layer, but switch the generated PR content from full
   Kubernetes manifests to `HomeVM` / `HomeApp` resources.

Recommended target architecture:

```text
Port.io
  -> GitHub Actions
  -> GitHub pull request
  -> Flux / Argo CD
  -> Crossplane HomeVM / HomeApp
  -> Cozystack, Traefik, Tailscale, Cloudflare, Knative
```

## Candidate Crossplane APIs

Initial custom APIs worth considering:

| Kind | Purpose |
| --- | --- |
| `HomeVM` | Create a VM with standard disk, network, and exposure settings. |
| `HomeApp` | Create a normal Kubernetes app with public or private ingress. |
| `HomeKnativeService` | Create a Knative app with standardized autoscaling policy. |
| `HomeVCluster` | Create an isolated tenant-style Kubernetes environment later. |

Suggested `HomeVM.spec.exposure` modes:

| Mode | Result |
| --- | --- |
| `none` | VM has no additional ingress. |
| `private-ssh` | Tailscale SSH service only. |
| `private-http` | `*.internal.kanadome.com` via Tailscale and Traefik websecure. |
| `public-http` | `*.kanadome.com` via Cloudflare Tunnel and Traefik. |

## GitHub Actions Role With Crossplane

GitHub Actions is still useful in the Crossplane model.

Its responsibility becomes smaller:

1. Receive the Port action payload.
2. Validate names, domains, sizes, and exposure mode.
3. Render a short `HomeVM` or `HomeApp` YAML.
4. Open a pull request.
5. Report status back to Port.

GitHub Actions should not directly create Kubernetes resources. Git should remain
the source of truth.

## Crossplane Guardrails

If Crossplane is introduced, define these guardrails before production use:

- `public-http` requires review before merge.
- Hostnames must match the exposure mode.
- Private hosts must end with `.internal.kanadome.com`.
- Public hosts must end with `.kanadome.com` and must not use the apex domain.
- Large instance types require explicit approval.
- Crossplane compositions should set labels and annotations that identify the
  owning `HomeVM` or `HomeApp`.
- Deleting a `HomeVM` should have a documented policy for whether disks are
  retained or deleted.
- Crossplane status should be visible in runbooks and, eventually, Port.

## Crossplane Open Questions

Before implementing Crossplane, decide:

- Whether `HomeVM` should live in `tenant-root` or a dedicated platform
  namespace.
- Whether generated disks should be retained on deletion by default.
- Whether public VM HTTP should be allowed at all, or if public exposure should
  prefer Knative / normal app workloads.
- How to model SSH keys safely.
- How much status should be synced back into Port.
- Whether Crossplane should manage only Cozystack resources or also Cloudflare /
  Tailscale resources later.

## Current Decision

No Port.io integration has been installed or configured yet. Crossplane has also
not been installed or configured for this purpose.

The UI-independent backend has started:

- Resource-specific GitHub Actions workflows can generate GitOps pull requests
  from manual workflow inputs.
- The currently enabled generation target is VM resources only:
  `vm-private-ssh`, `vm-private-http`, and `vm-public-http`.
- `home-server/scripts/render-home-resource.sh` contains the validation and
  manifest rendering logic.
- `home-server/runbooks/home-resource-generation.md` documents the flow.

This keeps the future UI replaceable. Backstage, Port, or a custom portal should
call the same GitHub workflow instead of applying resources directly.
