# Tests

Repository tests live here. They validate GitOps layout and platform policy;
they do not create live cluster resources.

Run them with:

```bash
nix develop -c pytest home-server/tests
```

`home-server/scripts/ci/gitops-preflight.sh` is the CI entrypoint and calls this
test suite.

Test scopes:

- `policy/`: static repository policy tests for GitOps layout and generated
  resource boundaries;
- `fixtures/`: future valid and invalid examples for policy tests.

Live smoke tests remain in `home-server/scripts/smoke/`, and operational
restore drills remain in `home-server/scripts/ops/`, because they act on a live
cluster rather than repository fixtures.
