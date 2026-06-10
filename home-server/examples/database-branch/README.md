# DatabaseBranch Examples

These examples show the first PR preview workflow for the database branching
MVP.

Generate a branch request for pull request 123:

```sh
nix develop -c home-server/scripts/ops/databasebranch-preview-yaml.sh \
  --namespace app-preview \
  --source app-main \
  --pr 123 \
  --app-repo kanadomekei/example-app \
  --database app \
  --owner app \
  --ttl 72h
```

The generated `DatabaseBranch` creates a temporary CloudNativePG cluster and a
connection Secret named `<branch>-pg-<owner>`, for example
`app-main-pr-123-pg-app`.

Preview apps should consume that Secret directly:

```yaml
env:
  - name: DATABASE_URL
    valueFrom:
      secretKeyRef:
        name: app-main-pr-123-pg-app
        key: uri
```

Use GitOps for normal operation:

1. Generate `DatabaseBranch` YAML for the PR.
2. Commit it under the workload app path or attach it to a GitOps PR.
3. Let Flux apply the branch.
4. Point the preview app at the generated branch Secret.
5. Delete the `DatabaseBranch` on PR close or let TTL cleanup expire it.
