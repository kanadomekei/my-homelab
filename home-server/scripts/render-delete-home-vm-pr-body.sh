#!/usr/bin/env bash
set -euo pipefail

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-vm}"
DELETE_DISK="${DELETE_DISK:-true}"

cat <<EOF
<!-- home-resource-delete: name=${NAME} namespace=${NAMESPACE} -->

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

It adds an in-cluster Argo CD cleanup hook:

\`\`\`text
home-server/apps/vm/generated/cleanup-${NAME}.yaml
\`\`\`

## What Will Be Removed After Merge

Expected resources for direct Kairos KubeVirt VMs:

\`\`\`text
Secret: vm-instance-${NAME}-ssh-keys
Secret: vm-instance-${NAME}-cloud-init
DataVolume: vm-disk-${NAME}-root
VirtualMachine: vm-instance-${NAME}
Service: ${NAME}-tailscale
\`\`\`

Legacy Cozystack VM resources are also checked during cleanup when deleting an
old generated VM:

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

Current implementation stores VM and disk resources in the same generated
manifest, so deleting this manifest removes the VM and its root disk from Git.

The VM Argo CD app has pruning enabled, but Cozystack VM custom resources may
remain as orphaned live resources after a manifest is removed from Git. This PR
adds a PostSync hook Job that runs inside the cluster and deletes residual
resources for this VM in namespace \`${NAMESPACE}\`.

The external
\`Cleanup deleted VM live resources\` workflow runs after merged
\`Delete VM ...\` pull requests when \`HOME_CLUSTER_KUBECONFIG_B64\` is
configured. If that secret is not configured, run the cleanup script locally.
The default kubeconfig points at the private API server
\`https://192.168.11.10:6443\`, so GitHub-hosted runners cannot reach it. For
automatic cleanup from GitHub Actions, set repository variable
\`HOME_CLUSTER_RUNNER_LABEL\` to a self-hosted runner inside the home network.

## Verify After Merge

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get vmdisk,vminstance,vm,vmi,svc -n ${NAMESPACE} | grep ${NAME}
\`\`\`

The command should return no VM-related resources after Argo CD finishes syncing
and any required explicit cleanup.

Automated or local cleanup uses:

\`\`\`bash
NAME=${NAME} NAMESPACE=${NAMESPACE} DRY_RUN=true \\
  KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  bash home-server/scripts/cleanup-deleted-vm-live-resources.sh

NAME=${NAME} NAMESPACE=${NAMESPACE} DRY_RUN=false \\
  KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  bash home-server/scripts/cleanup-deleted-vm-live-resources.sh
\`\`\`

## Review Checklist

- [ ] This is the intended VM.
- [ ] Any needed data has been backed up.
- [ ] Root disk deletion is acceptable.
- [ ] \`home-server/apps/vm/kustomization.yaml\` no longer references this manifest.
EOF
