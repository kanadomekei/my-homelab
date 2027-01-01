# my-homelab

The configuration of a home Kubernetes cluster (`home-cloud`) and of the PC that
runs its local LLM. The goal is stable home operation: few parts, tested
backups, and recovery steps that fit on one page.

## Layout

| Path | Content |
| --- | --- |
| `k8s/clusters/plain-talos` | Entry point for Flux. `units/` lists every component and what it depends on |
| `k8s/core` | Network, storage, secrets and certificates. Nothing else works without them |
| `k8s/platform` | Backup, monitoring, registry, virtualization and UIs |
| `k8s/workloads` | What the cluster is for: the VM, the bridge to the LLM PC and the build Pod |
| `talos` | Node configuration without secrets, and PXE boot |
| `cloudflare` | R2 lifecycle rules |
| `hosts/rtx4070` | The Ubuntu PC: LLM stack and the backup timers |
| `scripts` | `ci/` checks the repository, `ops/` acts on the cluster, `build/` makes images |
| `tests` | Tests for the policy check and the PC configuration |
| `docs` | [Architecture](docs/architecture.md), references and runbooks |

## Daily Use

```bash
nix develop                          # all tools; see docs/runbooks/dev-shell.md
scripts/ops/status-check.sh daily    # is everything healthy?
scripts/ops/status-check.sh weekly   # also public endpoints, R2 and recovery drills
scripts/ci/gitops-preflight.sh       # the same checks as CI
```

A merge to `main` reaches the cluster within a minute. How to change something:
[docs/runbooks/gitops-change-management.md](docs/runbooks/gitops-change-management.md).

## When Something Breaks

| Symptom | Runbook |
| --- | --- |
| Anything looks wrong | [status-check](docs/runbooks/status-check.md) |
| Vault is sealed, or a node was restarted | [vault-manual-unseal](docs/runbooks/vault-manual-unseal.md) |
| Data was lost | [velero-restore-drill](docs/runbooks/velero-restore-drill.md) |
| The control plane or the whole cluster was lost | [plain-k8s-destructive-rebuild](docs/runbooks/plain-k8s-destructive-rebuild.md) |
| The optional Hyper-V node | [hyperv-talos-worker](docs/runbooks/hyperv-talos-worker.md) |

## Secrets

This repository is public. Secrets live in Vault, and the files that can rebuild
the cluster live in `.local/`, which Git ignores. Do not write weaknesses or the
location of recovery copies into this repository.
