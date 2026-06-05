# Plain Talos Backup Overlay

This overlay adapts the current Velero GitOps base for the future plain
Kubernetes cluster.

It reuses the existing SOPS-managed Cloudflare R2 credentials. Before final
rebuild, decide whether the replacement cluster should keep the same bucket and
prefixes or use separately scoped backup credentials.

Render without applying:

```bash
kubectl kustomize home-server/clusters/plain-talos/backup
```
