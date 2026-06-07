# Home Server

This directory contains documentation and bootstrap inputs for the `home-cloud`
plain Talos/Kubernetes cluster.

## Start Here

- Current cluster summary: `docs/current-state.md`
- Architecture details: `docs/architecture.md`
- Daily operations: `docs/operations.md`
- Recovery/reinstall notes: `docs/recovery.md`
- Public access notes: `docs/public-access.md`
- Security and secret handling: `docs/security.md`
- Virtualization notes: `docs/virtualization.md`
- Runbook index: `docs/runbooks/README.md`
- Development shell: `docs/runbooks/dev-shell.md`

## Current Scope

This documentation covers the current plain Talos/Kubernetes homelab:

- Talos Linux bootstrap and recovery;
- Flux-managed Kubernetes add-ons;
- Cilium networking and Hubble;
- Rook/Ceph storage and dashboard;
- Vault and External Secrets Operator;
- Kite and Pixie;
- KubeVirt, CDI, KubeVirt Manager, and Kata Containers.

## Layout

- `bootstrap/`: Initial install, reinstall, and recovery inputs.
- `docs/`: Current state, architecture, operations, recovery, security, public access, and virtualization notes.
- `gitops/apps/`: User-facing applications.
- `gitops/network/`: Cilium and Cloudflare Tunnel.
- `gitops/observability/`: Observability integrations.
- `gitops/security/`: Vault and External Secrets Operator.
- `gitops/storage/`: Rook/Ceph target manifests.
- `gitops/virtualization/`: KubeVirt, CDI, KubeVirt Manager, and Kata RuntimeClass.
- `docs/runbooks/`: Task-oriented operational procedures.
- `scripts/`: Local helper scripts.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/my-cozystack/.local/plain-talos-rebuild/`
- `/home/kanadome/my-cozystack/.local/vault-init.json`
- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
