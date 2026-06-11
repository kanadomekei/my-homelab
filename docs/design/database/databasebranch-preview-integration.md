# DatabaseBranch Preview Integration

This note defines the boundary for creating preview `DatabaseBranch` resources
from application pull requests.

Current status: GitHub Actions based preview PR automation is deferred. The
repository keeps the manual GitOps helper, but does not currently install a
workflow that accepts `workflow_dispatch` or `repository_dispatch` events.

The durable control-plane contract is the `DatabaseBranch` Kubernetes API plus
GitOps manifests reconciled by Flux. A future GitHub Actions workflow, GitHub
App, Portal, or Platform API can use the same contract later.

## Goals

- Allow an application pull request to request a schema-only preview database.
- Keep preview database creation auditable through Git history and pull
  requests.
- Keep application repositories thin; they should request a preview database,
  not generate platform YAML.
- Avoid giving application workflows direct Kubernetes credentials.
- Preserve a path to a future GitHub App, portal, or platform API without
  changing the `DatabaseBranch` resource shape.

## Non-Goals

- No direct `kubectl apply`, `kubectl create`, or `kubectl delete` from GitHub
  Actions.
- No automatic merge of preview create or cleanup pull requests in the MVP.
- No per-application copy of the DatabaseBranch YAML generation logic.
- No online data branch or data copy. The MVP remains schema-only.

## Responsibility Split

| Area | Application repository | Platform repository |
| --- | --- | --- |
| PR lifecycle detection | Owns app PR events | May receive dispatch events |
| Preview request payload | Sends a small contract payload | Validates and normalizes payload |
| GitOps YAML generation | No | Yes |
| Kubernetes writes | No | No direct writes from workflow |
| Actual cluster reconciliation | No | Flux applies merged GitOps state |
| DatabaseBranch controller | No | Runs in cluster |

The intended future flow is:

```text
app repo pull_request event
  -> repository_dispatch to platform repo
  -> platform workflow generates GitOps preview YAML
  -> platform workflow opens a GitOps pull request
  -> human review and merge
  -> Flux reconciles
  -> DatabaseBranch controller creates or deletes the branch database
```

## Deferred Dispatch Contract

If GitHub Actions integration is reintroduced, the platform repository should
accept two entry points:

- `workflow_dispatch` for manual platform-side smoke testing;
- `repository_dispatch` with type `databasebranch-preview` for app-side
  integration.

The normalized contract is:

| Field | Required | Example | Meaning |
| --- | --- | --- | --- |
| `action` | Yes | `create` | `create` or `delete`. |
| `appRepo` | Yes | `kanadomekei/example-app` | Repository that owns the app PR. |
| `prNumber` | Yes | `123` | Application pull request number. |
| `namespace` | Yes | `database-branch-smoke` | Namespace containing the source `DatabaseInstance`. |
| `sourceInstance` | Yes | `app-main` | Source `DatabaseInstance` name. |
| `database` | Yes | `app` | Database name inside the branch cluster. |
| `owner` | Yes | `app` | Database owner role. |
| `ttl` | Yes | `72h` | Preview lifetime. |
| `storageSize` | Yes | `1Gi` | Branch PVC size. |
| `baseBranch` | Yes | `main` | GitOps base branch for the generated pull request. |

For backward compatibility, the platform entry point may also accept `source`
as an alias for `sourceInstance`.

Example `repository_dispatch` payload:

```json
{
  "event_type": "databasebranch-preview",
  "client_payload": {
    "action": "create",
    "appRepo": "kanadomekei/example-app",
    "prNumber": 123,
    "namespace": "database-branch-smoke",
    "sourceInstance": "app-main",
    "database": "app",
    "owner": "app",
    "ttl": "72h",
    "storageSize": "1Gi",
    "baseBranch": "main"
  }
}
```

## State Transitions

MVP behavior is intentionally conservative.

| App PR event | Platform action | Result |
| --- | --- | --- |
| `opened` | `create` request | Open a GitOps PR adding `<sourceInstance>-pr-<prNumber>.yaml`. |
| `reopened` | `create` request | Open a GitOps PR for the same preview branch. |
| `synchronize` | No default action | The branch database is schema-only and not tied to every commit. |
| `closed` or `merged` | `delete` request | Open a GitOps cleanup PR removing the preview YAML. |
| TTL expiry | Controller cleanup | Runtime resources expire even if Git cleanup is delayed. |

The MVP does not auto-merge create or cleanup PRs. Auto-merge can be added later
after quota, ownership, and notification behavior are clearer.

## Naming and Ownership

The default branch name is:

```text
<sourceInstance>-pr-<prNumber>
```

The generated `DatabaseBranch` carries:

- `platform.kanadome.com/preview: "true"`;
- `platform.kanadome.com/pr-number`;
- `platform.kanadome.com/app-repo`;
- source and connection-secret annotations.

`sourceInstance` is allowlisted in the platform helper. The current MVP
allowlist is `app-main`.

## Permissions

Application repositories should not receive Kubernetes credentials.

If GitHub Actions integration is reintroduced, the app-side token should only
need permission to call `repository_dispatch` on the platform repository. The
platform workflow would need:

- `contents: write`, to push the generated GitOps branch;
- `pull-requests: write`, to open the GitOps PR.

Any platform entry point must not run `kubectl apply`, `kubectl create`, or
`kubectl delete`. Rendering with `kubectl kustomize` is allowed because it does
not write to the cluster.

## Policy Tests

Policy tests should enforce the active helper boundary:

- generated manifests include `appRepo`, PR number, TTL, namespace, source, and
  connection secret metadata;
- preview manifests are created only under the platform preview directory.
- the helper rejects unallowlisted source instances;
- future workflow tests should be added only when workflow automation is
  reintroduced.

## Future Portal or GitHub App

A future portal or GitHub App should use the same normalized contract. It may
replace GitHub Actions as the entry point, but it should still produce one of
these outcomes:

- open a GitOps pull request;
- or write a higher-level request object that is reconciled into a GitOps pull
  request.

`DatabaseBranch` should remain the cluster API that represents the desired
preview database.
