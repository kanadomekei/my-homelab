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

The VM Argo CD app has pruning enabled, but Cozystack VM custom resources may
remain as orphaned live resources after this PR is merged. Verify the target VM
after sync and delete any remaining live resources explicitly.

## Verify After Merge

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get vmdisk,vminstance,vm,vmi,svc -n ${NAMESPACE} | grep ${NAME}
\`\`\`

The command should return no VM-related resources after Argo CD finishes syncing
and any required explicit cleanup.

## Review Checklist

- [ ] This is the intended VM.
- [ ] Any needed data has been backed up.
- [ ] Root disk deletion is acceptable.
- [ ] \`home-server/apps/vm/kustomization.yaml\` no longer references this manifest.
EOF
