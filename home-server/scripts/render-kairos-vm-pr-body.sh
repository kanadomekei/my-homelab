#!/usr/bin/env bash
set -euo pipefail

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-kairos/${IMAGE_NAME}/${IMAGE_VERSION}/${IMAGE_NAME}-${IMAGE_VERSION}.qcow2}"
IMAGE_URL="${IMAGE_URL:-https://garage.kanadome.com/kairos-images/kairos/${IMAGE_NAME}/${IMAGE_VERSION}/${IMAGE_NAME}-${IMAGE_VERSION}.qcow2}"
CPU_CORES="${CPU_CORES:-2}"
MEMORY="${MEMORY:-2Gi}"
DISK_SIZE="${DISK_SIZE:-20Gi}"
TAILSCALE_HOSTNAME="${TAILSCALE_HOSTNAME:-$NAME}"
BACKUP_ENABLED="${BACKUP_ENABLED:-false}"
RUN_STRATEGY="${RUN_STRATEGY:-Always}"

TAILSCALE_FQDN="${TAILSCALE_HOSTNAME}.taild5011b.ts.net"

cat <<EOF
## Summary

Create an immutable Kairos VM with direct KubeVirt resources.

This pull request only changes Git. After merge, Argo CD reconciles the VM
resources into the cluster.

## Access After Merge

Tailscale SSH endpoint:

\`\`\`text
${TAILSCALE_FQDN}
\`\`\`

Default SSH command:

\`\`\`bash
ssh kairos@${TAILSCALE_FQDN}
\`\`\`

If you need to choose a specific private key:

\`\`\`bash
ssh -i ~/.ssh/id_ed25519 kairos@${TAILSCALE_FQDN}
\`\`\`

If this VM name was reused and SSH reports a host key mismatch:

\`\`\`bash
ssh-keygen -f ~/.ssh/known_hosts -R ${TAILSCALE_FQDN}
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
| Image object key | \`${IMAGE_OBJECT_KEY}\` |
| Image URL | \`${IMAGE_URL}\` |
| Tailscale hostname | \`${TAILSCALE_FQDN}\` |

## Generated Resources

\`\`\`text
Secret: vm-instance-${NAME}-ssh-keys
Secret: vm-instance-${NAME}-cloud-init
DataVolume: vm-disk-${NAME}-root
VirtualMachine: vm-instance-${NAME}
Service: ${NAME}-tailscale
\`\`\`

## Verify After Merge And Sync

Wait for Argo CD to reconcile:

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n argocd get app cozystack-apps-vm \\
  -o jsonpath='{.status.sync.status} {.status.health.status}{"\\n"}'
\`\`\`

Check that CDI imported the disk and KubeVirt started the VM:

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n ${NAMESPACE} get datavolume,vm,vmi,svc | grep ${NAME}

KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n ${NAMESPACE} wait datavolume/vm-disk-${NAME}-root \\
  --for=jsonpath='{.status.phase}'=Succeeded --timeout=20m

KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n ${NAMESPACE} wait vm/vm-instance-${NAME} \\
  --for=condition=Ready --timeout=10m

KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n ${NAMESPACE} get svc ${NAME}-tailscale -o wide
\`\`\`

Verify the guest OS:

\`\`\`bash
ssh -i ~/.ssh/id_ed25519 kairos@${TAILSCALE_FQDN} \\
  'id && kairos-agent --version && sudo kairos-agent state | sed -n "/^boot:/p;/kairos:/,/^[^ ]/p"'
\`\`\`

The generated VM includes a one-time boot normalization stage. If the imported
disk starts in \`recovery_boot\`, the guest should automatically select the
\`cos\` entry and reboot into \`active_boot\`.

If you connect during the recovery-to-active transition and SSH reports a host
key mismatch, clear the old key and reconnect:

\`\`\`bash
ssh-keygen -f ~/.ssh/known_hosts -R ${TAILSCALE_FQDN}
ssh -i ~/.ssh/id_ed25519 kairos@${TAILSCALE_FQDN}
\`\`\`

If the VM remains in \`recovery_boot\`, run the normalization manually:

\`\`\`bash
ssh -i ~/.ssh/id_ed25519 kairos@${TAILSCALE_FQDN} \\
  'sudo kairos-agent bootentry --select cos && sudo reboot'
\`\`\`

Expected baseline after selecting \`cos\`:

\`\`\`text
user: kairos
boot: active_boot
kairos.flavor: ubuntu
kairos.version: v3.7.2
\`\`\`

## Delete Later

Use the \`Delete Kairos VM\` GitHub Actions workflow with:

\`\`\`text
name: ${NAME}
namespace: ${NAMESPACE}
delete_disk: true
\`\`\`

## Review Checklist

- [ ] Image version exists in Garage and is intended for this VM.
- [ ] Tailscale hostname is unique and easy to recognize.
- [ ] SSH key is a public key only.
- [ ] CPU, memory, and disk size are appropriate.
- [ ] \`expires-at\` is reasonable.
- [ ] Backup label matches the intended lifecycle.
- [ ] Generated manifest is included in \`home-server/apps/vm/kustomization.yaml\`.
EOF
