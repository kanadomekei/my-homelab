#!/usr/bin/env bash
set -euo pipefail

RESOURCE_KIND="${RESOURCE_KIND:-}"
NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
HOST="${HOST:-}"
INSTANCE_PROFILE="${INSTANCE_PROFILE:-ubuntu}"
INSTANCE_TYPE="${INSTANCE_TYPE:-u1.medium}"
DISK_SIZE="${DISK_SIZE:-30Gi}"
HTTP_PORT="${HTTP_PORT:-8080}"

case "$RESOURCE_KIND" in
  vm-private-ssh)
    summary="Create a private SSH VM reachable only through Tailscale."
    access_details="SSH command:

\`\`\`bash
ssh ubuntu@${NAME}.taild5011b.ts.net
\`\`\`

If you need to choose a specific private key:

\`\`\`bash
ssh -i ~/.ssh/id_ed25519 ubuntu@${NAME}.taild5011b.ts.net
\`\`\`"
    extra_resources="Service: ${NAME}-tailscale
Tailscale hostname: ${NAME}.taild5011b.ts.net"
    ;;
  vm-private-http)
    summary="Create a VM with private HTTPS access through Tailscale and Traefik."
    access_details="Private URL:

\`\`\`text
https://${HOST}
\`\`\`

The VM HTTP service forwards to port \`${HTTP_PORT}\` inside the VM."
    extra_resources="Service: ${NAME}-http
Route host: ${HOST}"
    ;;
  vm-public-http)
    summary="Create a VM with public HTTPS access through Cloudflare Tunnel and Traefik."
    access_details="Public URL:

\`\`\`text
https://${HOST}
\`\`\`

The VM HTTP service forwards to port \`${HTTP_PORT}\` inside the VM."
    extra_resources="Service: ${NAME}-http
Route host: ${HOST}"
    ;;
  *)
    summary="Create a home resource."
    access_details="No access details are available for resource kind \`${RESOURCE_KIND}\`."
    extra_resources="No extra resources documented."
    ;;
esac

cat <<EOF
## Summary

${summary}

## Access After Merge

${access_details}

## Resource Details

| Field | Value |
| --- | --- |
| Resource kind | \`${RESOURCE_KIND}\` |
| Name | \`${NAME}\` |
| Namespace | \`${NAMESPACE}\` |
| Owner | \`${OWNER}\` |
| Purpose | \`${PURPOSE}\` |
| Expires at | \`${EXPIRES_AT}\` |
| Instance profile | \`${INSTANCE_PROFILE}\` |
| Instance type | \`${INSTANCE_TYPE}\` |
| Disk size | \`${DISK_SIZE}\` |

## Generated Resources

Base resources:

\`\`\`text
VMDisk: ${NAME}-root
VMInstance: ${NAME}
\`\`\`

Mode-specific resources:

\`\`\`text
${extra_resources}
\`\`\`

## Verify After Merge

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get vmdisk,vminstance,vm,vmi,svc -n ${NAMESPACE} | grep ${NAME}
\`\`\`

For private SSH, check the Tailscale Service:

\`\`\`bash
KUBECONFIG=/home/kanadome/my-cozystack/kubeconfig kubectl get svc ${NAME}-tailscale -n ${NAMESPACE} -o wide
\`\`\`

## Review Checklist

- [ ] Public exposure is intended if this is \`vm-public-http\`.
- [ ] \`expires-at\` is reasonable.
- [ ] SSH key is a public key only.
- [ ] Instance size and disk size are appropriate.
- [ ] Generated manifest is included in \`home-server/apps/vm/kustomization.yaml\`.
EOF
