#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

fail() {
  echo "::error::$1"
  exit 1
}

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:-}"
IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-}"
IMAGE_URL="${IMAGE_URL:-}"
IMAGE_INTERNAL_IMPORT_URL="${IMAGE_INTERNAL_IMPORT_URL:-}"
IMAGE_SHA256="${IMAGE_SHA256:-}"
CPU_CORES="${CPU_CORES:-2}"
MEMORY="${MEMORY:-2Gi}"
DISK_SIZE="${DISK_SIZE:-20Gi}"
TAILSCALE_HOSTNAME="${TAILSCALE_HOSTNAME:-$NAME}"
BACKUP_ENABLED="${BACKUP_ENABLED:-false}"
RUN_STRATEGY="${RUN_STRATEGY:-Always}"
CDI_SECRET_NAME="${CDI_SECRET_NAME:-garage-kairos-cdi-s3-credentials}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "name must be a Kubernetes-safe DNS label"
[[ "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "namespace must be a Kubernetes-safe DNS label"
[[ "$OWNER" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "owner must be a simple lowercase label"
[[ -n "$PURPOSE" ]] || fail "purpose is required"
[[ "$EXPIRES_AT" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]] || fail "expires_at must be YYYY-MM-DD, for example 2026-06-10"
[[ -n "$SSH_PUBLIC_KEY" ]] || fail "ssh_public_key is required"
[[ "$SSH_PUBLIC_KEY" =~ ^ssh-(rsa|ed25519)[[:space:]] ]] || fail "ssh_public_key must be an OpenSSH public key"
[[ "$IMAGE_NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "image_name must be a DNS label"
[[ "$IMAGE_VERSION" =~ ^[A-Za-z0-9._+-]+$ ]] || fail "image_version is required and must be version-like"
if [[ -n "$IMAGE_SHA256" ]]; then
  [[ "$IMAGE_SHA256" =~ ^[a-f0-9]{64}$ ]] || fail "image_sha256 must be a hex sha256"
fi
[[ "$CPU_CORES" =~ ^[0-9]+$ ]] || fail "cpu_cores must be numeric"
[[ "$MEMORY" =~ ^[0-9]+(Mi|Gi)$ ]] || fail "memory must look like 2048Mi or 2Gi"
[[ "$DISK_SIZE" =~ ^[0-9]+Gi$ ]] || fail "disk_size must look like 10Gi"
[[ "$TAILSCALE_HOSTNAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "tailscale_hostname must be a DNS label"
[[ "$BACKUP_ENABLED" == "true" || "$BACKUP_ENABLED" == "false" ]] || fail "backup_enabled must be true or false"
[[ "$RUN_STRATEGY" =~ ^(Always|Manual|Halted)$ ]] || fail "run_strategy must be Always, Manual, or Halted"

catalog_file="$(kairos_catalog_file "$IMAGE_NAME" "$IMAGE_VERSION")"
if [[ -f "$catalog_file" ]]; then
  IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-$(kairos_catalog_value "$catalog_file" objectKey)}"
  IMAGE_URL="${IMAGE_URL:-$(kairos_catalog_value "$catalog_file" url)}"
  IMAGE_INTERNAL_IMPORT_URL="${IMAGE_INTERNAL_IMPORT_URL:-$(kairos_catalog_value "$catalog_file" internalImportURL)}"
  IMAGE_SHA256="${IMAGE_SHA256:-$(kairos_catalog_value "$catalog_file" sha256)}"
elif [[ -z "$IMAGE_OBJECT_KEY" && -z "$IMAGE_URL" ]]; then
  fail "image catalog not found: $catalog_file. Build and merge the image catalog PR first, or provide image_object_key/image_url overrides."
fi

IMAGE_OBJECT_KEY="${IMAGE_OBJECT_KEY:-$(kairos_object_key "$IMAGE_NAME" "$IMAGE_VERSION")}"

if [[ -z "$IMAGE_URL" ]]; then
  IMAGE_URL="$(kairos_object_url "https://garage.kanadome.com" "kairos-images" "$IMAGE_OBJECT_KEY")"
fi

if [[ -z "$IMAGE_INTERNAL_IMPORT_URL" ]]; then
  IMAGE_INTERNAL_IMPORT_URL="$(kairos_internal_import_url "$IMAGE_OBJECT_KEY")"
fi

[[ "$IMAGE_URL" =~ ^https://garage\.kanadome\.com/kairos-images/.+\.qcow2$ ]] || fail "image_url must be a Garage qcow2 URL"
[[ "$IMAGE_INTERNAL_IMPORT_URL" =~ ^http://garage\.garage\.svc\.cozy\.local:3900/kairos-images/.+\.qcow2$ ]] || fail "image_internal_import_url must be the internal Garage qcow2 URL"
if [[ -n "$IMAGE_SHA256" ]]; then
  [[ "$IMAGE_SHA256" =~ ^[a-f0-9]{64}$ ]] || fail "catalog sha256 must be a hex sha256"
fi

FILE="home-server/apps/vm/generated/${NAME}.yaml"
mkdir -p "$(dirname "$FILE")"

labels="    kanadome.com/managed-by: home-platform
    kanadome.com/owner: ${OWNER}
    kanadome.com/purpose: ${PURPOSE}
    kanadome.com/expires-at: \"${EXPIRES_AT}\"
    kanadome.com/exposure: private-ssh
    kanadome.com/vm-runtime: kubevirt-direct
    kanadome.com/os-family: kairos
    kanadome.com/image-name: ${IMAGE_NAME}
    kanadome.com/image-version: \"${IMAGE_VERSION}\"
    kanadome.com/backup: \"${BACKUP_ENABLED}\""

annotations="    kanadome.com/image-object-key: \"${IMAGE_OBJECT_KEY}\"
    kanadome.com/image-url: \"${IMAGE_URL}\"
    kanadome.com/image-internal-import-url: \"${IMAGE_INTERNAL_IMPORT_URL}\"
    kanadome.com/image-sha256: \"${IMAGE_SHA256:-unknown}\"
    kanadome.com/image-catalog: \"${catalog_file}\""

pod_labels="        kanadome.com/managed-by: home-platform
        kanadome.com/owner: ${OWNER}
        kanadome.com/purpose: ${PURPOSE}
        kanadome.com/expires-at: \"${EXPIRES_AT}\"
        kanadome.com/exposure: private-ssh
        kanadome.com/vm-runtime: kubevirt-direct
        kanadome.com/os-family: kairos
        kanadome.com/image-name: ${IMAGE_NAME}
        kanadome.com/image-version: \"${IMAGE_VERSION}\"
        kanadome.com/backup: \"${BACKUP_ENABLED}\""

cat >"$FILE" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: vm-instance-${NAME}-ssh-keys
  namespace: ${NAMESPACE}
  labels:
${labels}
  annotations:
${annotations}
type: Opaque
stringData:
  key0: ${SSH_PUBLIC_KEY}
---
apiVersion: v1
kind: Secret
metadata:
  name: vm-instance-${NAME}-cloud-init
  namespace: ${NAMESPACE}
  labels:
${labels}
  annotations:
${annotations}
type: Opaque
stringData:
  userdata: |
    #cloud-config
    ssh_authorized_keys:
      - "${SSH_PUBLIC_KEY}"
    users:
      - name: kairos
        groups:
          - admin
        sudo: ALL=(ALL) NOPASSWD:ALL
        ssh_authorized_keys:
          - "${SSH_PUBLIC_KEY}"
    stages:
      boot:
        - name: Install kairos SSH authorized key
          commands:
            - "install -d -m 700 -o kairos -g kairos /home/kairos/.ssh"
            - 'printf "%s\n" "${SSH_PUBLIC_KEY}" > /home/kairos/.ssh/authorized_keys'
            - "chown kairos:kairos /home/kairos/.ssh/authorized_keys"
            - "chmod 600 /home/kairos/.ssh/authorized_keys"
        - name: Prefer normal Kairos boot entry on first recovery boot
          commands:
            - |
              if ! command -v kairos-agent >/dev/null 2>&1; then
                exit 0
              fi

              if ! kairos-agent state 2>/dev/null | grep -q 'boot: recovery_boot'; then
                exit 0
              fi

              marker="/oem/kanadome-active-boot-selected"
              if [ -f "\${marker}" ]; then
                exit 0
              fi

              mkdir -p /oem || true
              if kairos-agent bootentry --select cos; then
                touch "\${marker}" || true
                reboot
              fi
---
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  name: vm-disk-${NAME}-root
  namespace: ${NAMESPACE}
  annotations:
    cdi.kubevirt.io/storage.bind.immediate.requested: "true"
${annotations}
  labels:
${labels}
spec:
  contentType: kubevirt
  source:
    s3:
      url: ${IMAGE_INTERNAL_IMPORT_URL}
      secretRef: ${CDI_SECRET_NAME}
  storage:
    storageClassName: replicated
    resources:
      requests:
        storage: ${DISK_SIZE}
---
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: vm-instance-${NAME}
  namespace: ${NAMESPACE}
  labels:
${labels}
  annotations:
${annotations}
spec:
  runStrategy: ${RUN_STRATEGY}
  template:
    metadata:
      annotations:
        kubevirt.io/allow-pod-bridge-network-live-migration: "true"
      labels:
        app.kubernetes.io/instance: vm-instance-${NAME}
        app.kubernetes.io/name: vm-instance
${pod_labels}
    spec:
      architecture: amd64
      accessCredentials:
        - sshPublicKey:
            propagationMethod:
              noCloud: {}
            source:
              secret:
                secretName: vm-instance-${NAME}-ssh-keys
      domain:
        machine:
          type: q35
        firmware:
          bootloader:
            efi:
              secureBoot: false
        cpu:
          cores: ${CPU_CORES}
        resources:
          requests:
            memory: ${MEMORY}
        devices:
          disks:
            - bootOrder: 1
              disk:
                bus: virtio
              name: disk-${NAME}-root
            - disk: {}
              name: cloudinitdisk
          interfaces:
            - bridge: {}
              name: default
      networks:
        - name: default
          pod: {}
      terminationGracePeriodSeconds: 30
      volumes:
        - name: disk-${NAME}-root
          dataVolume:
            name: vm-disk-${NAME}-root
        - name: cloudinitdisk
          cloudInitNoCloud:
            secretRef:
              name: vm-instance-${NAME}-cloud-init
---
apiVersion: v1
kind: Service
metadata:
  name: ${NAME}-tailscale
  namespace: ${NAMESPACE}
  labels:
${labels}
  annotations:
${annotations}
    tailscale.com/hostname: ${TAILSCALE_HOSTNAME}
spec:
  type: LoadBalancer
  loadBalancerClass: tailscale
  selector:
    app.kubernetes.io/instance: vm-instance-${NAME}
    app.kubernetes.io/name: vm-instance
  ports:
    - name: ssh
      port: 22
      targetPort: 22
      protocol: TCP
EOF

{
  echo "apiVersion: kustomize.config.k8s.io/v1beta1"
  echo "kind: Kustomization"
  echo
  mapfile -t resources < <(find home-server/apps/vm/generated -maxdepth 1 -name '*.yaml' -printf '  - generated/%f\n' | sort)
  if [[ "${#resources[@]}" -eq 0 ]]; then
    echo "resources: []"
  else
    echo "resources:"
    printf '%s\n' "${resources[@]}"
  fi
} > home-server/apps/vm/kustomization.yaml

echo "Generated $FILE"
