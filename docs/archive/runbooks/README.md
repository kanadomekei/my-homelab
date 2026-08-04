# Runbooks

Run commands from `/home/kanadome/prod/my-homelab` unless a runbook says
otherwise. Use `nix develop` or `nix develop -c <command>` so the expected
Kubernetes, Talos, Flux, Cloudflare, backup, and validation tools are present.

## Routine Operations

| Runbook | Use When |
| --- | --- |
| `status-check.md` | Running daily, weekly, monthly, or quarterly cluster health checks. |
| `alerting.md` | Checking Prometheus, Alertmanager, alert rules, and manual checks behind alerts. |
| `cloudflare-access-inventory.md` | Auditing public endpoints, Cloudflare Tunnel rules, Access policies, and DNS/Tunnel drift. |
| `cilium-lb-ipam-l2.md` | Checking or rolling back Cilium L2 VM LAN exposure. |
| `database-branch.md` | Checking DatabaseInstance, schema-only DatabaseBranch, preview Secret, and TTL cleanup behavior. |
| `virtualization.md` | Checking KubeVirt, CDI, Kata, VM disk snapshot flow, and vendored manifest updates. |
| `hyperv-talos-worker.md` | Provisioning, stopping, starting, or rebuilding the optional Hyper-V Talos worker. |

## Change Management

| Runbook | Use When |
| --- | --- |
| `dev-shell.md` | Entering the reproducible local tool environment or checking which CLIs are included. |
| `gitops-change-management.md` | Rendering, validating, diffing, reconciling, suspending, or resuming Flux-managed changes. |

## Secrets And Recovery

| Runbook | Use When |
| --- | --- |
| `vault-manual-unseal.md` | Unsealing Vault, updating Vault-backed app secrets, taking Raft snapshots, or restoring Vault. |
| `velero-restore-drill.md` | Proving Velero/R2 backups, app PVC restores, CSI snapshots, and VM PVC restore procedures. |
| `plain-k8s-destructive-rebuild.md` | Rebuilding the plain Talos/Kubernetes cluster or rehearsing destructive recovery. |

## Evidence

- `restore-drill-evidence.json` records the latest restore/tabletop drill
  evidence consumed by `dev/scripts/ci/restore-drill-status.py`.
- Keep evidence factual and concise. Do not paste secrets, kubeconfigs, Vault
  tokens, R2 credentials, or private keys.

## Choosing A Runbook

| Symptom Or Task | Start Here |
| --- | --- |
| A node, Pod, HelmRelease, or Flux Kustomization looks unhealthy | `status-check.md` |
| Vault Pod restarted and reports sealed | `vault-manual-unseal.md` |
| A GitOps change needs review before merge or reconcile | `gitops-change-management.md` |
| A backup schedule, restore, or snapshot needs validation | `velero-restore-drill.md` |
| A public URL is down or Access behavior changed | `cloudflare-access-inventory.md` |
| VM LAN LoadBalancer IP or L2 announcement behavior changed | `cilium-lb-ipam-l2.md` |
| Database branch or preview DB behavior changed | `database-branch.md` |
| Alerts are firing or not firing as expected | `alerting.md` |
| KubeVirt, CDI, Kata, or VM snapshot behavior needs checking | `virtualization.md` |
| The optional Hyper-V Talos worker needs provisioning or lifecycle operations | `hyperv-talos-worker.md` |
| Local tools are missing from PATH | `dev-shell.md` |
| Full cluster rebuild is required | `plain-k8s-destructive-rebuild.md` |
