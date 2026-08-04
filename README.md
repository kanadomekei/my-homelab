# my-homelab

This repository contains the `home-cloud` Kubernetes platform. It started as a
home server, but the target shape is a developer-focused IaaS/PaaS platform with
a Svelte portal, Go Platform API, GitOps-managed platform foundations, and
AI-assisted operations.

## Start Here

1. Documentation map: `docs/README.md`
2. Current cluster summary: `docs/archive/current-state.md`
3. Architecture details: `docs/archive/architecture.md`
4. Daily operations: `docs/archive/operations.md`
5. Component references: `docs/archive/reference/README.md`
6. Runbook index: `docs/archive/runbooks/README.md`
7. Development shell: `docs/archive/runbooks/dev-shell.md`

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
- `k8s/infrastructure/`: Cluster-wide substrate such as networking,
  storage, security, backup, observability, serverless, and virtualization
  operators.
- `k8s/control-plane/`: Platform APIs, catalogs, platform UIs,
  Crossplane packages, database operators, registry, and virtual-cluster
  services.
- `k8s/resources/`: Concrete ComputeInstances, database clusters,
  apps, virtual cluster instances, smoke resources, and production resources.
- `dev/bootstrap/`: Initial install, reinstall, and recovery inputs.
- `dev/nix/`: Nix-related helper notes and future Nix modules.
- `dev/scripts/`: Local, CI, build, smoke, and operational helper scripts.
- `docs/`: Documentation entry point.
- `docs/design/`: Active platform architecture and API design notes.
- `docs/archive/`: Older architecture notes, references, runbooks, examples,
  decisions, and current-state snapshots.
- `platform/database/`: Database migration inputs validated by CI.
- `tests/`: Repository policy tests.

## Sensitive Local Files

These live files are intentionally not committed:

- `/home/kanadome/prod/my-homelab/.local/plain-talos-rebuild/`
- `/home/kanadome/prod/my-homelab/.local/vault-init.json`
- `/home/kanadome/prod/my-homelab/kubeconfig`
- `/home/kanadome/prod/my-homelab/talosconfig`
- `/home/kanadome/prod/my-homelab/talosconfig.encrypted`

Do not paste API tokens, kubeconfig contents, or private keys into these docs.
