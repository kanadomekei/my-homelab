#!/usr/bin/env bash
set -euo pipefail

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
[[ "$CPU_CORES" =~ ^[0-9]+$ ]] || fail "cpu_cores must be numeric"
[[ "$MEMORY" =~ ^[0-9]+(Mi|Gi)$ ]] || fail "memory must look like 2048Mi or 2Gi"
[[ "$DISK_SIZE" =~ ^[0-9]+Gi$ ]] || fail "disk_size must look like 10Gi"
[[ "$TAILSCALE_HOSTNAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "tailscale_hostname must be a DNS label"
[[ "$BACKUP_ENABLED" == "true" || "$BACKUP_ENABLED" == "false" ]] || fail "backup_enabled must be true or false"
[[ "$RUN_STRATEGY" =~ ^(Always|Manual|Halted)$ ]] || fail "run_strategy must be Always, Manual, or Halted"

if [[ -z "$IMAGE_OBJECT_KEY" ]]; then
  IMAGE_OBJECT_KEY="kairos/${IMAGE_NAME}/${IMAGE_VERSION}/${IMAGE_NAME}-${IMAGE_VERSION}.qcow2"
fi

if [[ -z "$IMAGE_URL" ]]; then
  IMAGE_URL="https://garage.kanadome.com/kairos-images/${IMAGE_OBJECT_KEY}"
fi

[[ "$IMAGE_URL" =~ ^https://garage\.kanadome\.com/kairos-images/.+\.qcow2$ ]] || fail "image_url must be a Garage qcow2 URL"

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
        - name: Normalize Kairos boot entry
          commands:
            - 'sh -c "if kairos-agent state | grep -q \"^boot: recovery_boot\" && [ ! -e /oem/kanadome-cos-boot-normalized ]; then touch /oem/kanadome-cos-boot-normalized; kairos-agent bootentry --select cos; reboot; fi"'
---
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  name: vm-disk-${NAME}-root
  namespace: ${NAMESPACE}
  annotations:
    cdi.kubevirt.io/storage.bind.immediate.requested: "true"
  labels:
${labels}
spec:
  contentType: kubevirt
  source:
    s3:
      url: ${IMAGE_URL}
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
