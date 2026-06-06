# Home Server

This directory is the GitOps and documentation root for the `home-cloud` plain
Talos/Kubernetes cluster.

## Start Here

- Current cluster summary: `docs/current-state.md`
- Architecture details: `docs/architecture.md`
- Next work items: `docs/roadmap.md`
- Daily operations: `docs/operations.md`
- Recovery/reinstall notes: `docs/recovery.md`
- Runbook index: `runbooks/README.md`
- Branch and PR workflow: `runbooks/branch-pr-workflow.md`
- Secret handling: `runbooks/secrets.md`
- Development shell: `runbooks/dev-shell.md`

## GitOps Boundary

Flux owns cluster infrastructure and shared platform services from this
directory. Argo CD owns tenant/application resources under `apps/`.

Do not manage the same Kubernetes object from both Flux and Argo CD. Persistent
resources, especially VM disks and database PVCs, should have explicit deletion
runbooks before pruning is enabled.

## Layout

- `apps/`: Tenant/app resources managed by Argo CD.
- `bootstrap/`: Initial install, reinstall, and recovery inputs.
- `docs/`: Architecture, current state, roadmap, and policy notes.
- `gitops/`: Flux and Argo CD control-plane resources.
- `runbooks/`: Task-oriented operational procedures.
- `scripts/`: Local helper scripts.
- `secrets/`: SOPS-encrypted Kubernetes Secrets decrypted by Flux.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`
- `/home/kanadome/my-cozystack/.tailscale-oauth.env`
- `/home/kanadome/.config/sops/age/keys.txt`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
