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

Expected resources for normal Cozystack VMs:

\`\`\`text
VMDisk: ${NAME}-root
VMInstance: ${NAME}
Service: ${NAME}-tailscale or ${NAME}-http, depending on the VM mode
IngressRoute/Ingress: only if the VM used HTTP exposure
\`\`\`

Expected resources for Kairos direct KubeVirt VMs:

\`\`\`text
Secret: vm-instance-${NAME}-ssh-keys
Secret: vm-instance-${NAME}-cloud-init
DataVolume: vm-disk-${NAME}-root
VirtualMachine: vm-instance-${NAME}
Service: ${NAME}-tailscale
\`\`\`

Disk deletion policy:

\`\`\`text
delete_disk: ${DELETE_DISK}
\`\`\`

Current implementation stores VM and disk resources in the same generated
manifest, so deleting this manifest removes the VM and its root disk from Git.

Argo CD currently has pruning disabled for this app. After this PR is merged,
delete any old live resources once the app has reconciled to the new Git
revision.

Manual cleanup command for Kairos direct KubeVirt VMs:

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl -n ${NAMESPACE} delete vm vm-instance-${NAME} --ignore-not-found
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl -n ${NAMESPACE} delete svc ${NAME}-tailscale --ignore-not-found
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl -n ${NAMESPACE} delete datavolume vm-disk-${NAME}-root --ignore-not-found
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl -n ${NAMESPACE} delete secret vm-instance-${NAME}-cloud-init vm-instance-${NAME}-ssh-keys --ignore-not-found
\`\`\`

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
