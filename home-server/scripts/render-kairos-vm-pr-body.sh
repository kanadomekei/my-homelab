#!/usr/bin/env bash
set -euo pipefail

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
IMAGE_NAME="${IMAGE_NAME:-hadron}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
IMAGE_URL="${IMAGE_URL:-https://garage.kanadome.com/kairos-images/kairos/${IMAGE_NAME}/${IMAGE_VERSION}/${IMAGE_NAME}-${IMAGE_VERSION}.qcow2}"
CPU_CORES="${CPU_CORES:-2}"
MEMORY="${MEMORY:-2Gi}"
DISK_SIZE="${DISK_SIZE:-10Gi}"
TAILSCALE_HOSTNAME="${TAILSCALE_HOSTNAME:-$NAME}"
BACKUP_ENABLED="${BACKUP_ENABLED:-false}"
RUN_STRATEGY="${RUN_STRATEGY:-Always}"

cat <<EOF
## Summary

Create an immutable Kairos VM with direct KubeVirt resources.

## Access After Merge

SSH:

\`\`\`bash
ssh kairos@${TAILSCALE_HOSTNAME}.taild5011b.ts.net
\`\`\`

If you need to choose a specific private key:

\`\`\`bash
ssh -i ~/.ssh/id_ed25519 kairos@${TAILSCALE_HOSTNAME}.taild5011b.ts.net
\`\`\`

## Resource Details

| Field | Value |
| --- | --- |
| Name | \`${NAME}\` |
| Namespace | \`${NAMESPACE}\` |
| Owner | \`${OWNER}\` |
| Purpose | \`${PURPOSE}\` |
| Expires at | \`${EXPIRES_AT}\` |
| CPU cores | \`${CPU_CORES}\` |
| Memory | \`${MEMORY}\` |
| Disk size | \`${DISK_SIZE}\` |
| Run strategy | \`${RUN_STRATEGY}\` |
| Backup enabled | \`${BACKUP_ENABLED}\` |
| Image name | \`${IMAGE_NAME}\` |
| Image version | \`${IMAGE_VERSION}\` |
| Image URL | \`${IMAGE_URL}\` |
| Tailscale hostname | \`${TAILSCALE_HOSTNAME}.taild5011b.ts.net\` |

## Generated Resources

\`\`\`text
Secret: vm-instance-${NAME}-ssh-keys
Secret: vm-instance-${NAME}-cloud-init
DataVolume: vm-disk-${NAME}-root
VirtualMachine: vm-instance-${NAME}
Service: ${NAME}-tailscale
\`\`\`

## Verify After Merge

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get datavolume,vm,vmi,svc -n ${NAMESPACE} | grep ${NAME}
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get svc ${NAME}-tailscale -n ${NAMESPACE} -o wide
\`\`\`

## Review Checklist

- [ ] Image version exists in Garage and is intended for this VM.
- [ ] SSH key is a public key only.
- [ ] CPU, memory, and disk size are appropriate.
- [ ] \`expires-at\` is reasonable.
- [ ] Backup label matches the intended lifecycle.
- [ ] Generated manifest is included in \`home-server/apps/vm/kustomization.yaml\`.
EOF
