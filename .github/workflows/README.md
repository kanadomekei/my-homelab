# GitHub Actions

Workflows are split by responsibility:

- `gitops-validate.yaml`: repository-wide GitOps offline preflight validation.
- `portal-validate.yaml`: SvelteKit portal install, check, and static build validation.

Portal UI screenshots are intentionally manual for now. Paste them into the PR
template's `Screenshots` section when a PR changes Portal screens.

DatabaseBranch preview GitOps PR automation is intentionally not active right
now. Keep preview branch creation manual through
`dev/scripts/ops/databasebranch-preview-gitops.sh` until the Portal or
Platform API ownership model is decided.
