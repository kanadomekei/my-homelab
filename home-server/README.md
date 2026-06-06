# Home Server

This directory contains documentation and bootstrap inputs for the `home-cloud`
plain Talos/Kubernetes cluster.

## Start Here

- Current cluster summary: `docs/current-state.md`
- Architecture details: `docs/architecture.md`
- Daily operations: `docs/operations.md`
- Recovery/reinstall notes: `docs/recovery.md`
- Runbook index: `runbooks/README.md`
- Development shell: `runbooks/dev-shell.md`

## Current Scope

This documentation intentionally covers only the current plain Kubernetes base:

- Talos Linux bootstrap and recovery;
- Kubernetes core status checks;
- Cilium networking;
- Rook/Ceph storage.

Documents for services that are not currently installed have been removed.

## Layout

- `bootstrap/`: Initial install, reinstall, and recovery inputs.
- `docs/`: Current state, architecture, operations, recovery, and security notes.
- `gitops/storage/`: Rook/Ceph target manifests.
- `runbooks/`: Task-oriented operational procedures.
- `scripts/`: Local helper scripts.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`
- `/home/kanadome/.config/sops/age/keys.txt`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
