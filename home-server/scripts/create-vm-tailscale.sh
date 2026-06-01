#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Create a Cozystack VMInstance and expose its SSH port inside the Tailscale tailnet.

Usage:
  VM_NAME=ubuntu-ssh-01 SSH_PUBLIC_KEY="$(cat ~/.ssh/id_ed25519.pub)" ./create-vm-tailscale.sh

Optional environment variables:
  KUBECONFIG_PATH     Default: /home/kanadome/my-cozystack/kubeconfig
  NAMESPACE           Default: tenant-root
  VM_NAME             Default: ubuntu-ssh-01
  IMAGE_URL           Default: Ubuntu 24.04 cloud image URL
  IMAGE_NAME          Optional. Use an existing Cozystack golden image instead of IMAGE_URL.
  INSTANCE_PROFILE    Default: ubuntu
  INSTANCE_TYPE       Default: u1.medium
  DISK_SIZE           Default: 30Gi
  STORAGE_CLASS       Default: replicated
  SSH_PUBLIC_KEY      Default: contents of ~/.ssh/id_ed25519.pub
  TAILSCALE_HOSTNAME  Default: same as VM_NAME
  WAIT                Default: true
  DRY_RUN             Default: false. Set true to validate without creating resources.
USAGE
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

KUBECONFIG_PATH="${KUBECONFIG_PATH:-/home/kanadome/my-cozystack/kubeconfig}"
NAMESPACE="${NAMESPACE:-tenant-root}"
VM_NAME="${VM_NAME:-ubuntu-ssh-01}"
IMAGE_URL="${IMAGE_URL:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img}"
IMAGE_NAME="${IMAGE_NAME:-}"
INSTANCE_PROFILE="${INSTANCE_PROFILE:-ubuntu}"
INSTANCE_TYPE="${INSTANCE_TYPE:-u1.medium}"
DISK_SIZE="${DISK_SIZE:-30Gi}"
STORAGE_CLASS="${STORAGE_CLASS:-replicated}"
TAILSCALE_HOSTNAME="${TAILSCALE_HOSTNAME:-$VM_NAME}"
WAIT="${WAIT:-true}"
DRY_RUN="${DRY_RUN:-false}"
DISK_NAME="${VM_NAME}-root"
SERVICE_NAME="${VM_NAME}-tailscale"
KUBEVIRT_VM_NAME="vm-instance-${VM_NAME}"

if [[ -z "${SSH_PUBLIC_KEY:-}" ]]; then
  SSH_KEY_FILE="${SSH_KEY_FILE:-$HOME/.ssh/id_ed25519.pub}"
  if [[ ! -f "$SSH_KEY_FILE" ]]; then
    echo "SSH_PUBLIC_KEY is not set and SSH key file was not found: $SSH_KEY_FILE" >&2
    echo "Set SSH_PUBLIC_KEY or SSH_KEY_FILE before running this script." >&2
    exit 1
  fi
  SSH_PUBLIC_KEY="$(<"$SSH_KEY_FILE")"
fi

if [[ ! -f "$KUBECONFIG_PATH" ]]; then
  echo "Kubeconfig was not found: $KUBECONFIG_PATH" >&2
  exit 1
fi

for bin in kubectl; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "Required command not found: $bin" >&2
    exit 1
  fi
done

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

if [[ -n "$IMAGE_NAME" ]]; then
  source_block="    image:
      name: ${IMAGE_NAME}"
  image_description="image=${IMAGE_NAME}"
else
  source_block="    http:
      url: ${IMAGE_URL}"
  image_description="url=${IMAGE_URL}"
fi

cat >"$tmp" <<EOF
apiVersion: apps.cozystack.io/v1alpha1
kind: VMDisk
metadata:
  name: ${DISK_NAME}
  namespace: ${NAMESPACE}
spec:
  storageClass: ${STORAGE_CLASS}
  storage: ${DISK_SIZE}
  source:
${source_block}
---
apiVersion: apps.cozystack.io/v1alpha1
kind: VMInstance
metadata:
  name: ${VM_NAME}
  namespace: ${NAMESPACE}
spec:
  external: false
  instanceType: ${INSTANCE_TYPE}
  runStrategy: Always
  instanceProfile: ${INSTANCE_PROFILE}
  sshKeys:
    - ${SSH_PUBLIC_KEY}
  disks:
    - name: ${DISK_NAME}
---
apiVersion: v1
kind: Service
metadata:
  name: ${SERVICE_NAME}
  namespace: ${NAMESPACE}
  annotations:
    tailscale.com/hostname: ${TAILSCALE_HOSTNAME}
spec:
  type: LoadBalancer
  loadBalancerClass: tailscale
  selector:
    app.kubernetes.io/instance: ${KUBEVIRT_VM_NAME}
    app.kubernetes.io/name: vm-instance
  ports:
    - name: ssh
      port: 22
      targetPort: 22
      protocol: TCP
EOF

echo "Applying VM and Tailscale SSH service:"
echo "  namespace:          $NAMESPACE"
echo "  vm:                 $VM_NAME"
echo "  disk:               $DISK_NAME ($DISK_SIZE, $STORAGE_CLASS, $image_description)"
echo "  instance:           $INSTANCE_TYPE / profile=$INSTANCE_PROFILE"
echo "  tailscale hostname: $TAILSCALE_HOSTNAME"

if [[ "$DRY_RUN" == "true" ]]; then
  KUBECONFIG="$KUBECONFIG_PATH" kubectl apply --dry-run=server -f "$tmp"
  echo "Dry run completed. No resources were created."
  exit 0
fi

KUBECONFIG="$KUBECONFIG_PATH" kubectl apply -f "$tmp"

if [[ "$WAIT" != "true" ]]; then
  exit 0
fi

echo "Waiting for VMInstance resources to appear..."
for _ in $(seq 1 120); do
  if KUBECONFIG="$KUBECONFIG_PATH" kubectl get vm "$KUBEVIRT_VM_NAME" -n "$NAMESPACE" >/dev/null 2>&1; then
    break
  fi
  sleep 5
done

echo "Waiting for VirtualMachineInstance to become Ready..."
for _ in $(seq 1 180); do
  if KUBECONFIG="$KUBECONFIG_PATH" kubectl get vmi "$KUBEVIRT_VM_NAME" -n "$NAMESPACE" >/dev/null 2>&1; then
    if KUBECONFIG="$KUBECONFIG_PATH" kubectl wait vmi "$KUBEVIRT_VM_NAME" -n "$NAMESPACE" --for=condition=Ready --timeout=10s >/dev/null 2>&1; then
      break
    fi
  fi
  sleep 10
done

echo "Waiting for Tailscale address..."
tailscale_address=""
for _ in $(seq 1 120); do
  tailscale_address="$(
    KUBECONFIG="$KUBECONFIG_PATH" kubectl get svc "$SERVICE_NAME" -n "$NAMESPACE" \
      -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true
  )"
  if [[ -n "$tailscale_address" ]]; then
    break
  fi
  sleep 5
done

echo
KUBECONFIG="$KUBECONFIG_PATH" kubectl get vmdisk,vminstance,vm,vmi,svc -n "$NAMESPACE" 2>/dev/null | grep -E "NAME|${VM_NAME}|${DISK_NAME}|${SERVICE_NAME}" || true

if [[ -n "$tailscale_address" ]]; then
  echo
  echo "SSH target:"
  echo "  ssh ubuntu@${tailscale_address}"
  echo
  echo "If MagicDNS is active, this should also work:"
  echo "  ssh ubuntu@${TAILSCALE_HOSTNAME}.taild5011b.ts.net"
else
  echo "Tailscale address was not assigned yet. Check later with:" >&2
  echo "  KUBECONFIG=$KUBECONFIG_PATH kubectl get svc -n $NAMESPACE $SERVICE_NAME -o wide" >&2
fi
