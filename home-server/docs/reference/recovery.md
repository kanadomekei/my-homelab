# Recovery

This page is the recovery reference map. Use the linked runbooks for commands
and evidence collection.

## Start By Failure Type

| Failure Or Task | Start With |
| --- | --- |
| Vault Pod is sealed after restart | `../runbooks/vault-manual-unseal.md` |
| Validate backup recoverability | `../runbooks/velero-restore-drill.md` |
| Restore application data from Velero | `../runbooks/velero-restore-drill.md` |
| Rehearse or perform full Talos/Kubernetes rebuild | `../runbooks/plain-k8s-destructive-rebuild.md` |
| Check cluster health after recovery | `../runbooks/status-check.md` |
| Validate Flux state after recovery | `../runbooks/gitops-change-management.md` |

## PXE Root

The PXE helper scripts default to:

```text
/home/kanadome/plain-talos-pxe
```

Override with `PXE_ROOT` when needed.

## Reinstall Flow

Use `../runbooks/plain-k8s-destructive-rebuild.md` for the full procedure.

1. Start the PXE HTTP/TFTP helpers.
2. Boot the target node through PXE.
3. Select the matching plain Talos install entry.
4. Wait for the node to boot Talos.
5. Verify with `talosctl` and `kubectl`.

## Local Generated Files

Plain Talos generated configs live under:

```text
.local/plain-talos-rebuild/
```

These files may contain Talos PKI and kubeconfig material. Do not commit them.

Vault init material, Vault Raft snapshots, kubeconfigs, talosconfigs, and R2
credentials must remain outside Git and outside chat logs.
