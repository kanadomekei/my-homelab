# Home Server

This directory contains documentation and bootstrap inputs for the `home-cloud`
plain Talos/Kubernetes cluster.

## Start Here

1. Documentation map: `docs/README.md`
2. Current cluster summary: `docs/current-state.md`
3. Architecture details: `docs/architecture.md`
4. Daily operations: `docs/operations.md`
5. Runbook index: `docs/runbooks/README.md`
6. Development shell: `docs/runbooks/dev-shell.md`

## Current Scope

This documentation covers the current plain Talos/Kubernetes homelab:

- Talos Linux bootstrap and recovery;
- Flux-managed Kubernetes add-ons;
- Cilium networking and Hubble;
- Rook/Ceph storage and dashboard;
- Vault and External Secrets Operator;
- Crossplane platform API foundation;
- Kite;
- KubeVirt, CDI, KubeVirt Manager, and Kata Containers.

## Layout

- `bootstrap/`: Initial install, reinstall, and recovery inputs.
- `docs/`: Reference documentation, current state, architecture, operations, recovery, security, public access, and virtualization notes.
- `gitops/apps/`: User-facing applications.
- `gitops/network/`: Cilium and Cloudflare Tunnel.
- `gitops/observability/`: Observability integrations.
- `gitops/platform/`: Crossplane and future platform API resources.
- `gitops/security/`: Vault and External Secrets Operator.
- `gitops/storage/`: Rook/Ceph target manifests.
- `gitops/virtualization/`: KubeVirt, CDI, KubeVirt Manager, and Kata RuntimeClass.
- `docs/runbooks/`: Step-by-step operational procedures.
- `scripts/`: Local helper scripts.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/my-cozystack/.local/plain-talos-rebuild/`
- `/home/kanadome/my-cozystack/.local/vault-init.json`
- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
