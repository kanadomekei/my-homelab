# Documentation

This directory is the reference layer for the `home-cloud` Talos/Kubernetes
cluster. Keep durable facts and design decisions here. Put repeatable command
procedures in `runbooks/`.

## Start Here

Read these first when you need orientation:

1. `current-state.md`: current cluster inventory, versions, enabled services,
   and public endpoints.
2. `architecture.md`: hardware, networking, storage, GitOps, and platform
   layout.
3. `operations.md`: daily command map and health-check entry points.
4. `reference/README.md`: component and capability reference docs.
5. `runbooks/README.md`: task-oriented procedures.

## Reference Docs

| Area | File | Purpose |
| --- | --- | --- |
| Current inventory | `current-state.md` | What is installed now, checked versions, nodes, and service URLs. |
| Architecture | `architecture.md` | Stable platform shape and component relationships. |
| Architecture details | `architecture/` | GitOps layout, layer ownership, and generated-resource boundaries. |
| Design notes | `design/` | Active designs before they become durable decisions or implementation docs. |
| Decisions | `decisions/` | Durable decisions that explain why the GitOps layout works this way. |
| Operations | `operations.md` | Common health commands and expected results. |
| Reference | `reference/` | Component and capability references for backup, observability, platform APIs, public access, recovery, security, and virtualization. |

## Runbook Groups

| Need | Start With |
| --- | --- |
| Daily or weekly health check | `runbooks/status-check.md` |
| Validate a GitOps change | `runbooks/gitops-change-management.md` |
| Enter the reproducible tool shell | `runbooks/dev-shell.md` |
| Unseal Vault or update Vault-backed secrets | `runbooks/vault-manual-unseal.md` |
| Validate backups or run a restore drill | `runbooks/velero-restore-drill.md` |
| Check alerts and monitoring health | `runbooks/alerting.md` |
| Inspect Cloudflare Tunnel and Access state | `runbooks/cloudflare-access-inventory.md` |
| Operate or recover Cilium LB IPAM and L2 VM LAN exposure | `runbooks/cilium-lb-ipam-l2.md` |
| Validate DatabaseInstance or DatabaseBranch preview DB behavior | `runbooks/database-branch.md` |
| Check KubeVirt, CDI, Kata, or VM snapshot operations | `runbooks/virtualization.md` |
| Rebuild the plain Talos/Kubernetes cluster | `runbooks/plain-k8s-destructive-rebuild.md` |

## Boundaries

- `docs/*.md` explains the cluster and records current state.
- `docs/architecture/*.md` records stable architecture guidance.
- `docs/reference/*.md` records component and capability reference material.
- `docs/design/*.md` records active design work and staged implementation
  plans.
- `docs/decisions/*.md` records durable design decisions.
- `docs/runbooks/*.md` gives step-by-step procedures.
- `../dev/bootstrap/` contains install and recovery inputs.
- `.local/` and root-level kubeconfig/talosconfig files may contain sensitive
  material and must stay out of Git.
