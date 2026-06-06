# Branch and Pull Request Workflow

Use this workflow for normal repository changes. The `main` branch is the
GitOps source of truth, so merging to `main` can change the cluster.

## Policy

- Do not push directly to `main` for normal work.
- Create a topic branch, commit the change there, and open a pull request.
- Merge only after checking the diff, generated manifests, and operational
  impact.

Emergency direct changes should be rare. If one is required, record why it was
needed and follow up with a normal PR that documents or cleans up the change.

## Branch Names

Use short, descriptive names:

- `codex/<topic>` for Codex-assisted manual changes.
- `docs/<topic>` for documentation-only changes.
- `fix/<topic>` for bug fixes.
- `feat/<topic>` for new capabilities.
- `ops/<topic>` for operational configuration changes.

Examples:

```text
codex/branch-pr-workflow
ops/traefik-alerts
```

## Manual Change Flow

Start from the latest `main`:

```bash
git switch main
git pull --ff-only origin main
git switch -c codex/<topic>
```

Make the change, then review it locally:

```bash
git status --short
git diff
```

Run targeted validation. Choose checks that match the change:

```bash
kubectl kustomize home-server/apps/vm
kubectl kustomize home-server/gitops
```

Commit and push the branch:

```bash
git add <changed-files>
git commit -m "<short imperative summary>"
git push -u origin codex/<topic>
```

Open a pull request:

```bash
gh pr create \
  --base main \
  --head codex/<topic> \
  --title "<clear title>" \
  --body "<what changed, why, validation, risk>"
```

## PR Review Checklist

Before merging, check:

- The PR has one clear purpose.
- No kubeconfigs, private keys, decrypted SOPS files, API tokens, or passwords
  are included.
- Public exposure is intentional for any `*.kanadome.com` route.
- Private exposure is intentional for any `*.internal.kanadome.com` route.
- Deletion PRs remove the intended manifests and do not remove unrelated
  resources.
- Argo CD pruning impact is understood for resources under `home-server/apps`.
- Flux/Argo CD ownership is not mixed for the same Kubernetes object.
- Relevant render or `kustomize` checks passed.
- Rollback is obvious: revert the PR or run the corresponding delete workflow.

## Merge Flow

Merge from GitHub after review. If using the CLI:

```bash
gh pr merge --merge --delete-branch
```

After merge, update the local checkout:

```bash
git switch main
git pull --ff-only origin main
```

For cluster-affecting changes, confirm reconciliation:

```bash
kubectl --kubeconfig kubeconfig get kustomizations -A
kubectl --kubeconfig kubeconfig get applications.argoproj.io -A
```

Then check the specific namespace or resource that the PR changed.

## Do Not

- Do not run `git push origin main` for normal changes.
- Do not force-push `main`.
- Do not mix unrelated cleanup with a functional change.
- Do not commit decrypted secrets, kubeconfigs, Talos private material, SSH
  private keys, or local token files.
