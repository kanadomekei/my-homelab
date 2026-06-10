# Tests

Repository tests live here. They validate GitOps layout and platform policy;
they do not create live cluster resources.

Run them with:

```bash
nix develop -c pytest tests
```

`scripts/ci/gitops-preflight.sh` is the CI entrypoint and calls this
test suite.

Test scopes:

- `policy/`: static repository policy tests for GitOps layout and generated
  resource boundaries;
- `fixtures/`: future valid and invalid examples for policy tests.

Live smoke tests remain in `scripts/smoke/`, and operational
restore drills remain in `scripts/ops/`, because they act on a live
cluster rather than repository fixtures.
