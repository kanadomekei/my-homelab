# Security

This page records security boundaries and operating decisions. Use
`../runbooks/vault-manual-unseal.md` for Vault commands.

## Rules

- Keep Talos PKI, kubeconfigs, Vault material, R2 credentials, and API tokens
  out of Git.
- Do not paste raw secrets into docs, runbooks, PR descriptions, issues,
  terminal transcripts, or chat logs.
- Store long-lived application and integration secrets in Vault.
- Use External Secrets Operator when an application still needs a native
  Kubernetes Secret.
- Treat Vault root token use as break-glass administration only.

## Vault

Vault is deployed by Flux into the `vault` namespace.

| Item | Current Setting |
| --- | --- |
| Storage | Integrated Raft |
| PVC storage class | `ceph-block` |
| Unseal model | Shamir manual unseal |
| UI exposure | ClusterIP-only by default |
| Routine procedure | `../runbooks/vault-manual-unseal.md` |

Manual unseal is an intentional operating decision. Do not add a Vault `seal`
stanza for cloud KMS or Transit auto-unseal unless that decision changes.

The Vault UI should not be exposed publicly unless Cloudflare Access, Vault
policies, and the intended operational workflow are designed first.

## Vault Recovery Material

Vault recovery depends on material that must exist outside the cluster:

- unseal keys;
- root token for break-glass tasks;
- recent Vault Raft snapshot;
- knowledge of the current Vault generation and restore target.

Repo-local working copies belong under ignored paths only:

```text
.local/vault-init.json
.local/vault-snapshots/
```

Use restrictive permissions:

- `.local/vault-init.json`: `0600`
- `.local/vault-snapshots/`: `0700`
- snapshot files: `0600`

Copy Vault init material and Raft snapshots to encrypted off-machine storage.
Do not rely on Velero alone for Vault recovery.

## External Secrets

External Secrets Operator reads from the `vault` `ClusterSecretStore`.
Application manifests should reference ordinary Kubernetes Secrets while
`ExternalSecret` resources define how those Secrets are materialized from
Vault.

Current Vault-backed Secrets:

| Kubernetes Secret | Vault Path |
| --- | --- |
| `velero/velero-cloud-credentials` | `secret/data/velero/cloudflare-r2` |
| `cloudflare-tunnel/home-lab-tunnel-token` | `secret/data/cloudflare/home-lab-tunnel` |
| `kite-system/kite-config` | `secret/data/kite/config` |
| `kite-system/kite-runtime` | `secret/data/kite/runtime` |
| `monitoring/grafana-admin-credentials` | `secret/data/grafana/admin` |
| `crossview/crossview-secrets` | `secret/data/crossview/config` |
| `vcluster-platform/vcluster-platform-admin` | `secret/data/vcluster-platform/admin` |
| `harbor/harbor-secrets` | `secret/data/harbor/config` |
| `harbor/harbor-robot-platform-publisher` | `secret/data/harbor/robot/platform-publisher` |
| `cert-manager/cloudflare-dns-api-token` | `secret/data/cert-manager/cloudflare-dns` |

Secrets intentionally not backed by Vault:

- Helm release state Secrets such as `sh.helm.release.v1.*`;
- operator-generated Rook/Ceph Secrets;
- Cilium and Hubble generated CA/TLS Secrets;
- External Secrets webhook TLS Secret;
- Flux bootstrap Secret;
- Kubernetes bootstrap token Secrets.

Do not move controller-generated Secrets into Vault unless the owning
controller supports that lifecycle. Do not move the Flux bootstrap Secret into
Vault while Flux is responsible for installing Vault and External Secrets
Operator; that creates a bootstrap dependency loop.

## Local Sensitive Files

These files or directories may contain credentials, private keys, or cluster
admin material:

```text
/home/kanadome/prod/my-homelab/.local/plain-talos-rebuild/
/home/kanadome/prod/my-homelab/.local/vault-init.json
/home/kanadome/prod/my-homelab/.local/vault-snapshots/
/home/kanadome/prod/my-homelab/kubeconfig
/home/kanadome/prod/my-homelab/talosconfig
/home/kanadome/prod/my-homelab/talosconfig.encrypted
```

Validate local handling with:

```bash
dev/scripts/ci/vault-material-status.py
```

CI runs the same policy in restricted mode through
`dev/scripts/ci/gitops-preflight.sh offline`.
