# DatabaseBranch Controller

This module contains the controller-runtime MVP for schema-only
`DatabaseBranch` lifecycle.

Current scope:

- watch `platform.kanadome.com/v1alpha1 DatabaseBranch`;
- validate same-namespace source `DatabaseInstance` readiness;
- resolve a database runtime adapter from the source `DatabaseInstance`;
- use the current `postgres-cloudnativepg` adapter to create a temporary
  CloudNativePG `Cluster`;
- run a runtime-specific schema-copy `Job`, currently
  `pg_dump --schema-only | psql`;
- publish branch endpoint details in status;
- clean up generated branch resources when the branch is deleted or its TTL
  expires.

The public CRD is still CloudNativePG/PostgreSQL-only in behavior. The adapter
boundary is internal so a future `mysql-percona` runtime can be added without
rewriting the common TTL, finalizer, status, and schema-copy workflow.

Run tests:

```sh
go test ./...
```

Publish a controller image:

```sh
nix develop -c home-server/scripts/build/database-branch-controller-image-publish.sh
```

The helper uses `ko` and writes the digest-pinned image reference to
`.local/images/database-branch-controller-image.txt`. It publishes to
`harbor.lan.kanadome.com/platform/database-branch-controller` by default.
Override `HARBOR_REGISTRY`, `HARBOR_PROJECT`, or
`DATABASE_BRANCH_CONTROLLER_IMAGE_REPO` before publishing elsewhere. If the
local Docker config is not already logged in, set `HARBOR_USERNAME` and
`HARBOR_PASSWORD`.

The GitOps Deployment should use a digest-pinned Harbor image. Publish a new
image before changing the Deployment image reference.
