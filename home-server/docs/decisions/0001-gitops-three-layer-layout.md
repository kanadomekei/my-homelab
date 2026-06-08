# 0001. Three-Layer GitOps Layout

Date: 2026-06-08

## Decision

GitOps manifests are organized into three layers:

- `infrastructure`: cluster substrate;
- `platform`: self-service APIs, catalogs, platform operators, and platform UIs;
- `workloads`: actual VM, database, app, and virtual cluster requests.

For VM workloads, Git stores a user-facing VM request and its required input
public key Secret or `ExternalSecret`. The preferred API name is now
`ComputeInstance`; the earlier `VMClaim` API remains only as a compatibility
API during migration. Crossplane generates the KubeVirt `VirtualMachine`, SSH
`Service`, and cloud-init `Secret`.

## Reason

The old layout mixed operators, platform APIs, catalogs, and actual workloads
across `platform`, `virtualization`, and `apps`. The three-layer layout makes
ownership easier to reason about and keeps generated resources out of Git.

Keeping both a high-level claim and the generated concrete YAML in Git creates
two owners for the same resource. That makes drift, pruning, and debugging
harder.

## Consequences

- Operators inspect generated resources in the cluster, but do not commit them
  back to Git.
- Examples may contain direct KubeVirt YAML, but new user-facing VM workloads
  should use `ComputeInstance`.
- `vm-workloads` pruning was temporarily disabled during the first direct VM to
  VM request migration, then re-enabled after Crossplane-generated resources
  were verified healthy.
