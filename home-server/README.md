# Home Server

This directory contains documentation and bootstrap inputs for the `home-cloud`
plain Talos/Kubernetes cluster.

## Start Here

1. Documentation map: `docs/README.md`
2. Current cluster summary: `docs/current-state.md`
3. Architecture details: `docs/architecture.md`
4. Daily operations: `docs/operations.md`
5. Component references: `docs/reference/README.md`
6. Runbook index: `docs/runbooks/README.md`
7. Development shell: `docs/runbooks/dev-shell.md`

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
- `docs/`: Documentation entry points, architecture notes, reference docs, designs, decisions, and runbooks.
- `gitops/infrastructure/`: Cluster-wide substrate such as networking, storage, security, backup, observability, serverless, and virtualization operators.
- `gitops/platform/`: Self-service APIs, catalogs, platform UIs, Crossplane packages, and platform operators.
- `gitops/workloads/`: ComputeInstances, database clusters, apps, and virtual cluster instances.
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
