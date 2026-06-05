#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-vm}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-}"
IMAGE_URL="${IMAGE_URL:-}"
IMAGE_INTERNAL_IMPORT_URL="${IMAGE_INTERNAL_IMPORT_URL:-}"
IMAGE_SHA256="${IMAGE_SHA256:-}"
CPU_CORES="${CPU_CORES:-2}"
MEMORY="${MEMORY:-2Gi}"
DISK_SIZE="${DISK_SIZE:-20Gi}"
STORAGE_CLASS="${STORAGE_CLASS:-ceph-block}"
TAILSCALE_HOSTNAME="${TAILSCALE_HOSTNAME:-$NAME}"
BACKUP_ENABLED="${BACKUP_ENABLED:-false}"
RUN_STRATEGY="${RUN_STRATEGY:-Always}"

catalog_file="$(kairos_catalog_file "$IMAGE_NAME" "$IMAGE_VERSION")"
if [[ -f "$catalog_file" ]]; then
  IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-$(kairos_catalog_value "$catalog_file" objectKey)}"
  IMAGE_URL="${IMAGE_URL:-$(kairos_catalog_value "$catalog_file" url)}"
  IMAGE_INTERNAL_IMPORT_URL="${IMAGE_INTERNAL_IMPORT_URL:-$(kairos_catalog_value "$catalog_file" internalImportURL)}"
  IMAGE_SHA256="${IMAGE_SHA256:-$(kairos_catalog_value "$catalog_file" sha256)}"
fi

IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-$(kairos_object_key "$IMAGE_NAME" "$IMAGE_VERSION")}"
IMAGE_URL="${IMAGE_URL:-$(kairos_object_url "https://garage.kanadome.com" "kairos-images" "$IMAGE_OBJECT_KEY")}"
IMAGE_INTERNAL_IMPORT_URL="${IMAGE_INTERNAL_IMPORT_URL:-$(kairos_internal_import_url "$IMAGE_OBJECT_KEY")}"
IMAGE_SHA256="${IMAGE_SHA256:-unknown}"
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
| StorageClass | \`${STORAGE_CLASS}\` |
| Run strategy | \`${RUN_STRATEGY}\` |
| Backup enabled | \`${BACKUP_ENABLED}\` |
| Image name | \`${IMAGE_NAME}\` |
| Image version | \`${IMAGE_VERSION}\` |
| Image object key | \`${IMAGE_OBJECT_KEY}\` |
| Public image URL | \`${IMAGE_URL}\` |
| DataVolume import URL | \`${IMAGE_INTERNAL_IMPORT_URL}\` |
| Image SHA256 | \`${IMAGE_SHA256}\` |
| Image catalog | \`${catalog_file}\` |
| Tailscale hostname | \`${TAILSCALE_FQDN}\` |

## Generated Resources

\`\`\`text
Secret: vm-instance-${NAME}-ssh-keys
Secret: vm-instance-${NAME}-cloud-init
DataVolume: vm-disk-${NAME}-root
VirtualMachine: vm-instance-${NAME}
Service: ${NAME}-tailscale
\`\`\`

The DataVolume imports from the internal Garage Service URL. The public Garage
URL remains in the catalog for human inspection and off-cluster checks.

## Verify After Merge And Sync

Wait for Argo CD to reconcile:

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig \\
  kubectl -n argocd get app platform-apps-vm \\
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

Expected baseline for the current standard Ubuntu Kairos image:

\`\`\`text
user: kairos
boot: active_boot
kairos.flavor: ubuntu
kairos.version: v3.7.2
\`\`\`

If the first boot reports \`boot: recovery_boot\`, normalize the boot entry:

\`\`\`bash
HOST=${TAILSCALE_FQDN} \\
  SSH_KEY=~/.ssh/id_ed25519 \\
  bash home-server/scripts/normalize-kairos-first-boot.sh
\`\`\`

## Delete Later

Use the \`Delete Kairos VM\` GitHub Actions workflow with:

\`\`\`text
name: ${NAME}
namespace: ${NAMESPACE}
delete_disk: true
\`\`\`

## Review Checklist

- [ ] Image version exists in Garage and the catalog checksum is intended.
- [ ] Tailscale hostname is unique and easy to recognize.
- [ ] SSH key is a public key only.
- [ ] CPU, memory, and disk size are appropriate.
- [ ] \`expires-at\` is reasonable.
- [ ] Backup label matches the intended lifecycle.
- [ ] Generated manifest is included in \`home-server/apps/vm/kustomization.yaml\`.
EOF
