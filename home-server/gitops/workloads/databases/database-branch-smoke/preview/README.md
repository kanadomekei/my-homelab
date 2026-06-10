# Database Branch Smoke Preview

This path is intentionally empty after the smoke branch is closed.

For a new preview or smoke run, add a generated `DatabaseBranch` manifest here,
commit it through GitOps, let Flux apply it, verify the branch, and remove the
manifest again to model PR-close cleanup. TTL remains the fallback cleanup
path if the GitOps removal is missed.
