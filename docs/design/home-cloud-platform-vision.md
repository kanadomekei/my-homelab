# Home Cloud Platform Vision

This note records the target architecture for turning the current home
Kubernetes cluster into a developer-focused IaaS/PaaS platform. It is a design
baseline before the detailed Platform API and portal design.

## Goal

The platform starts as a single-user home server, but the long-term goal is a
small cloud platform that other developers can use safely.

The target user experience is:

- create VMs from a web UI;
- create databases from a web UI;
- create schema-only database branches for preview and development;
- deploy applications with a Cloud Run or Render-like workflow;
- view URLs, status, logs, and connection information from the portal;
- let an AI assistant inspect, plan, and safely operate infrastructure through
  constrained platform tools.

The platform should feel closer to GCP Cloud Run, Render, PlanetScale, and Neon
than to a raw Kubernetes dashboard.

## High-Level Architecture

```text
User / Developer
  |
  v
SvelteKit Portal
  |
  v
Go Platform API
  |
  +-- ZITADEL
  |     login, user identity, organization, OIDC
  |
  +-- Platform DB
  |     tenants, projects, roles, operations, approvals, audit logs
  |
  +-- AI Tool Gateway
  |     narrow tool surface for AI-assisted operations
  |
  +-- Policy / Approval / Operation Engine
  |     dry-run, quota checks, approval, execution, rollback hooks
  |
  v
Kubernetes API
  |
  +-- Crossplane
  +-- custom controllers
  +-- KubeVirt
  +-- Knative
  +-- CloudNativePG
  +-- Percona MySQL
  +-- Harbor
  +-- Kyverno
```

The SvelteKit portal should not talk directly to Kubernetes. Browser clients
should only call the Go Platform API. The Platform API owns authentication,
authorization, validation, audit logging, and Kubernetes writes.

## Component Responsibilities

| Component | Responsibility |
| --- | --- |
| SvelteKit Portal | User-facing GUI, AI assistant UI, forms, status views |
| Go Platform API | Main control gateway, authz, tenant management, Kubernetes operations, connection info, audit, AI tool boundary |
| ZITADEL | Login, user identity, organization support, OIDC tokens |
| Platform DB | Tenants, projects, memberships, roles, operations, approvals, audit logs |
| AI Tool Gateway | Exposes only approved infrastructure operations to AI agents |
| Operation Engine | Plans, dry-runs, approvals, execution records, rollback hooks |
| Kubernetes | Runtime substrate for tenant and platform resources |
| Crossplane | Composition for platform resources such as `ComputeInstance` and `DatabaseInstance` |
| Custom Controllers | Lifecycle-heavy workflows such as `DatabaseBranch`, backup, restore, TTL cleanup |
| Kyverno | Admission and mutation policy enforcement |
| Kata Containers | Stronger isolation option for tenant workloads |
| GitOps / Flux | Declarative management of platform foundations and platform services |

## GitOps Boundary

GitOps remains the control method for the platform itself. It should not be the
only way for users to request resources.

Keep these in Git:

- infrastructure and platform controllers;
- operators;
- CRDs, XRDs, Compositions, and catalog definitions;
- default quota templates;
- Kyverno policies;
- Platform API and portal deployment;
- platform-owned UI tools and supporting services.

Create these through the Platform API:

- tenant namespaces;
- tenant projects and environments;
- user-requested `ComputeInstance` resources;
- user-requested `DatabaseInstance` resources;
- temporary `DatabaseBranch` resources;
- preview applications;
- short-lived or tenant-scoped resources.

Safety for GUI/API/AI-created resources comes from the Platform API, RBAC,
quota, Kyverno policy, approval gates, audit logs, controller finalizers, status
reporting, and rollback-oriented workflows.

For platform repository changes, AI may propose or open pull requests, but it
must not merge, reconcile, or mutate the platform GitOps source without a human
approval path.

## Tenant Model

The platform uses this domain model:

```text
Tenant = user or organization
Project = application, service, or product boundary
Environment = dev, prod, or preview execution boundary
```

Every environment maps to one Kubernetes namespace.

```text
t-{tenant}-{project}-{env}
```

Example:

```text
Tenant: kanadome
Project: blog

dev:
  t-kanadome-blog-dev

prod:
  t-kanadome-blog-prod

preview:
  t-kanadome-blog-preview
```

This keeps the user-facing model small while still giving Kubernetes a clear
namespace boundary for quota, network policy, secrets, and resource ownership.

## Preview Environments

`preview` means a short-lived environment used to test a pull request or
temporary change before it is promoted.

Example:

```text
PR #123
  AppService/blog-pr-123
  DatabaseBranch/blog-pr-123
  preview URL
```

The first design uses one preview namespace per project:

```text
t-kanadome-blog-preview
```

PR-specific resources are distinguished by labels:

```yaml
platform.kanadome.com/preview-id: pr-123
```

This avoids creating a large number of namespaces early. A future design can
move to one namespace per preview if stronger isolation or cleanup boundaries
are needed.

## Roles And Permissions

The first role model has three roles and two scopes.

```text
Roles:
  owner
  developer
  viewer

Scopes:
  tenant
  project
```

Role meaning:

| Role | Meaning |
| --- | --- |
| `owner` | Administrator. Can manage members, projects, environments, and dangerous operations. |
| `developer` | Developer. Can create and operate dev/preview VMs, databases, app services, and branches. |
| `viewer` | Read-only user. Can view status but cannot create, delete, or view secrets. |

Environment-specific restrictions:

| Environment | Rule |
| --- | --- |
| `dev` | Developers may create and delete resources. |
| `preview` | Developers may create and delete short-lived resources. TTL is expected. |
| `prod` | Create and delete are owner-only. Developers may deploy, power-cycle, and view connection info where allowed. |

Connection information and secret display:

- `owner` and `developer` may view connection info;
- `viewer` may not view secrets;
- every secret display must write an audit log entry;
- future designs may split `secret:view` into environment-specific permissions.

## Namespace, Quota, And Network Policy

When the Platform API creates an environment, it also creates baseline
Kubernetes controls:

- `Namespace`;
- `ResourceQuota`;
- `LimitRange`;
- `NetworkPolicy`;
- platform labels.

Namespace labels:

```yaml
platform.kanadome.com/tenant: kanadome
platform.kanadome.com/project: blog
platform.kanadome.com/environment: dev
platform.kanadome.com/managed-by: platform-api
```

Quota should be template-based by environment:

| Environment | Default posture |
| --- | --- |
| `dev` | Medium limits for iterative development. |
| `preview` | Smaller limits, TTL-oriented, lower blast radius. |
| `prod` | Larger limits, stricter deletion and exposure controls. |

Initial network policy posture:

- allow same-namespace traffic;
- allow DNS;
- allow traffic from platform ingress or gateway components where required;
- deny ingress from unrelated namespaces;
- keep egress broader at first and tighten later.

Production environment deletion should be owner-only. The MVP may disable prod
environment deletion entirely until backup, restore, and approval behavior are
well tested.

## Kyverno Policy

Kyverno should be part of the initial platform design. It provides an
admission-time safety layer for both human and AI-driven changes.

Initial policy goals:

- require platform ownership labels;
- deny privileged containers;
- deny `hostNetwork`, `hostPID`, and `hostIPC`;
- deny `hostPath`;
- deny privilege escalation;
- restrict allowed storage classes;
- restrict VM image choices to catalog values;
- restrict overly large storage requests;
- control `LoadBalancer` usage;
- enforce tenant namespace policy;
- optionally mutate tenant workload Pods to use a preferred runtime.

Kyverno is not a replacement for Platform API authorization. It is a second
line of defense if a bad request reaches the Kubernetes API.

## Kata Containers

Tenant workloads should prefer stronger isolation through Kata Containers, but
the exact enforcement level should be decided during implementation and smoke
testing.

Initial direction:

- Kata is the standard candidate for tenant app workloads;
- Kyverno manages runtime policy;
- do not force every Pod into Kata on day one;
- do not initially force platform controllers, operators, or database runtimes
  into Kata;
- validate database runtimes, build jobs, and Knative workloads before making
  Kata mandatory for them.

Tenant namespaces may carry a runtime policy label:

```yaml
platform.kanadome.com/workload-runtime: kata-preferred
```

Future values:

```text
kata-preferred
  Use Kata where the platform knows the workload supports it.

kata-required
  Reject workloads that do not use RuntimeClass/kata.
```

## AI-Native Operations

AI should be treated as a constrained platform operator, not as a cluster
administrator.

Core rules:

- AI never talks directly to the Kubernetes API;
- AI only uses Platform API tools;
- AI does not receive root or cluster-admin privileges;
- AI actions are recorded as `Operation` records;
- dangerous actions require approval;
- actions should go through plan, dry-run, and policy-check stages;
- execution results must be stored;
- rollback should be considered before execution;
- secret values should be hidden from AI by default.

AI operation levels:

| Level | Behavior | Examples |
| --- | --- | --- |
| L0 | Read-only | Status checks, log summaries, usage analysis |
| L1 | Proposal only | Resize recommendations, cleanup recommendations |
| L2 | Safe automatic execution | TTL-bound preview DB branch creation, dev cleanup |
| L3 | Approval-required execution | Prod DB resize, VM deletion, public exposure changes |
| L4 | Forbidden | Cluster-admin operations, Vault root, node destruction, policy disabling |

Example safe flow:

```text
User: "Increase the blog dev database to 10Gi."

AI:
  1. Reads current state through Platform API.
  2. Produces a plan.
  3. Runs dry-run and policy checks.
  4. Explains risk and expected outcome.
  5. Requests approval if required.
  6. Executes through Platform API.
  7. Checks result and records audit data.
```

## Platform API Implications

Because the platform is AI-native and multi-tenant, the Platform API must be
more than a CRUD backend. It is the safe operations gateway.

The detailed Platform API design should include:

- Resource API: VM, DB, DB branch, app, environment operations;
- Tenant API: tenants, projects, members, roles;
- Connection API: connection info and audited secret display;
- Operation API: plan, dry-run, execute, rollback;
- Approval API: approval flow for risky actions;
- Policy API: quota, RBAC, and admission pre-checks;
- Audit API: who did what, when, and why;
- AI Tool API: narrow, structured tools for AI agents.

The API should expose structured operations such as
`createDatabaseBranch(project, source, ttl)` instead of accepting arbitrary YAML
from AI or browser clients.

## Current Decisions

The following decisions are currently accepted for the next design phase:

1. Build a SvelteKit portal.
2. Build a Go Platform API.
3. Use ZITADEL for identity.
4. Use `Tenant`, `Project`, and `Environment` as the user-facing hierarchy.
5. Map every environment to one Kubernetes namespace.
6. Use `owner`, `developer`, and `viewer` roles.
7. Introduce Kyverno from the beginning.
8. Treat Kata Containers as the preferred tenant workload isolation direction.
9. Continue using GitOps for platform foundations.
10. Let GUI operations create high-level Kubernetes CRs through the Platform
    API.
11. Restrict AI to Platform API tools.
12. Route AI actions through planning, policy checks, approvals, and audit logs.

## Open Questions

- Which database should back the Platform API state: PostgreSQL on
  CloudNativePG, or another service?
- Should ZITADEL organizations map directly to platform tenants, or should the
  Platform API maintain its own tenant model and only reference ZITADEL users?
- Which operations require approval in the MVP?
- Which operations should AI be allowed to execute automatically at L2?
- How should connection information be redacted from AI contexts?
- Should preview environments eventually move from one namespace per project to
  one namespace per preview?
- Which tenant workloads can safely run with Kata on day one?
- Should Kyverno policies start in `Audit` mode for some workload classes, or
  enforce immediately for tenant namespaces?

