#!/usr/bin/env bash
set -euo pipefail

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
DELETE_DISK="${DELETE_DISK:-true}"

cat <<EOF
## Summary

Delete GitOps-managed VM \`${NAME}\`.

This removes the generated manifest:

\`\`\`text
home-server/apps/vm/generated/${NAME}.yaml
\`\`\`

It also updates:

\`\`\`text
home-server/apps/vm/kustomization.yaml
\`\`\`

## What Will Be Removed After Merge

Expected resources:

\`\`\`text
VMDisk: ${NAME}-root
VMInstance: ${NAME}
Service: ${NAME}-tailscale or ${NAME}-http, depending on the VM mode
IngressRoute/Ingress: only if the VM used HTTP exposure
\`\`\`

Disk deletion policy:

\`\`\`text
delete_disk: ${DELETE_DISK}
\`\`\`

Current implementation stores VM and disk in the same generated manifest, so
deleting this manifest removes both the VM and its root disk.

## Verify After Merge

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get vmdisk,vminstance,vm,vmi,svc -n ${NAMESPACE} | grep ${NAME}
\`\`\`

The command should return no VM-related resources after Argo CD finishes syncing.

## Review Checklist

- [ ] This is the intended VM.
- [ ] Any needed data has been backed up.
- [ ] Root disk deletion is acceptable.
- [ ] \`home-server/apps/vm/kustomization.yaml\` no longer references this manifest.
EOF
