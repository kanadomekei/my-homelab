# my-cozystack

This repository contains the `home-cloud` Kubernetes platform. It started as a
home server, but the target shape is a developer-focused IaaS/PaaS platform with
a Svelte portal, Go Platform API, GitOps-managed platform foundations, and
AI-assisted operations.

## Start Here

1. Documentation map: `docs/README.md`
2. Current cluster summary: `docs/current-state.md`
3. Architecture details: `docs/architecture.md`
4. Daily operations: `docs/operations.md`
5. Component references: `docs/reference/README.md`
6. Runbook index: `docs/runbooks/README.md`
7. Development shell: `docs/runbooks/dev-shell.md`

## Current Scope

The current deployed cluster is a plain Talos/Kubernetes homelab:

- Talos Linux bootstrap and recovery;
- Flux-managed Kubernetes add-ons;
- Cilium networking and Hubble;
- Rook/Ceph storage and dashboard;
- Vault and External Secrets Operator;
- Crossplane platform API foundation;
- Kite;
- KubeVirt, CDI, KubeVirt Manager, and Kata Containers.

## Layout

- `platform/api/`: Future Go Platform API.
- `platform/portal/`: Future SvelteKit portal.
- `platform/controllers/`: Platform-owned Kubernetes controllers.
- `platform/gitops/infrastructure/`: Cluster-wide substrate such as networking,
  storage, security, backup, observability, serverless, and virtualization
  operators.
- `platform/gitops/control-plane/`: Platform APIs, catalogs, platform UIs,
  Crossplane packages, database operators, registry, and virtual-cluster
  services.
- `platform/gitops/resources/`: Concrete ComputeInstances, database clusters,
  apps, virtual cluster instances, smoke resources, and production resources.
- `bootstrap/`: Initial install, reinstall, and recovery inputs.
- `docs/`: Documentation entry points, architecture notes, reference docs, designs, decisions, and runbooks.
- `docs/runbooks/`: Step-by-step operational procedures.
- `scripts/`: Local helper scripts.
- `tests/`: Repository policy tests.
- `database/`: Database migration inputs validated by CI.
- `examples/`: User-facing example manifests.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/my-cozystack/.local/plain-talos-rebuild/`
- `/home/kanadome/my-cozystack/.local/vault-init.json`
- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
