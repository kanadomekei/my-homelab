#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

RESOURCE_KIND="${RESOURCE_KIND:-}"
NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
OWNER="${OWNER:-keita}"
PURPOSE="${PURPOSE:-}"
EXPIRES_AT="${EXPIRES_AT:-}"
HOST="${HOST:-}"
SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:-}"
INSTANCE_PROFILE="${INSTANCE_PROFILE:-ubuntu}"
INSTANCE_TYPE="${INSTANCE_TYPE:-u1.medium}"
DISK_SIZE="${DISK_SIZE:-30Gi}"
HTTP_PORT="${HTTP_PORT:-8080}"
ALLOW_LEGACY_COZYSTACK_VM="${ALLOW_LEGACY_COZYSTACK_VM:-false}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "name must be a Kubernetes-safe DNS label"
[[ "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "namespace must be a Kubernetes-safe DNS label"
[[ "$OWNER" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "owner must be a simple lowercase label"
[[ -n "$PURPOSE" ]] || fail "purpose is required"
[[ "$EXPIRES_AT" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]] || fail "expires_at must be YYYY-MM-DD, for example 2026-06-10"
[[ "$HTTP_PORT" =~ ^[0-9]+$ ]] || fail "http_port must be numeric"
[[ "$DISK_SIZE" =~ ^[0-9]+Gi$ ]] || fail "disk_size must look like 30Gi"

if [[ "$ALLOW_LEGACY_COZYSTACK_VM" != "true" ]]; then
  fail "legacy Cozystack VM generation is disabled. Use the KubeVirt direct Kairos VM workflow, or set ALLOW_LEGACY_COZYSTACK_VM=true only for an intentional legacy migration."
fi

case "$RESOURCE_KIND" in
  vm-private-ssh)
    [[ -n "$SSH_PUBLIC_KEY" ]] || fail "ssh_public_key is required for VM modes"
    EXPOSURE="private-ssh"
    FILE="home-server/apps/vm/generated/${NAME}.yaml"
    ;;
  vm-private-http)
    [[ -n "$SSH_PUBLIC_KEY" ]] || fail "ssh_public_key is required for VM modes"
    [[ "$HOST" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?\.internal\.kanadome\.com$ ]] || fail "private HTTP host must be <name>.internal.kanadome.com"
    EXPOSURE="private-http"
    FILE="home-server/apps/vm/generated/${NAME}.yaml"
    ;;
  vm-public-http)
    [[ -n "$SSH_PUBLIC_KEY" ]] || fail "ssh_public_key is required for VM modes"
    [[ "$HOST" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?\.kanadome\.com$ ]] || fail "public HTTP host must be <name>.kanadome.com"
    [[ "$HOST" != "kanadome.com" ]] || fail "apex domain is reserved"
    EXPOSURE="public-http"
    FILE="home-server/apps/vm/generated/${NAME}.yaml"
    ;;
  *)
    fail "unsupported resource_kind: $RESOURCE_KIND"
    ;;
esac

mkdir -p "$(dirname "$FILE")"

labels="    kanadome.com/managed-by: home-platform
    kanadome.com/owner: ${OWNER}
    kanadome.com/purpose: ${PURPOSE}
    kanadome.com/expires-at: \"${EXPIRES_AT}\"
    kanadome.com/exposure: ${EXPOSURE}"

if [[ "$RESOURCE_KIND" == vm-* ]]; then
  cat >"$FILE" <<EOF
apiVersion: apps.cozystack.io/v1alpha1
kind: VMDisk
metadata:
  name: ${NAME}-root
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  storageClass: replicated
  storage: ${DISK_SIZE}
  source:
    http:
      url: https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
---
apiVersion: apps.cozystack.io/v1alpha1
kind: VMInstance
metadata:
  name: ${NAME}
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  external: false
  instanceType: ${INSTANCE_TYPE}
  runStrategy: Always
  instanceProfile: ${INSTANCE_PROFILE}
  sshKeys:
    - ${SSH_PUBLIC_KEY}
  disks:
    - name: ${NAME}-root
EOF
fi

if [[ "$RESOURCE_KIND" == "vm-private-ssh" ]]; then
  cat >>"$FILE" <<EOF
---
apiVersion: v1
kind: Service
metadata:
  name: ${NAME}-tailscale
  namespace: ${NAMESPACE}
  labels:
${labels}
  annotations:
    tailscale.com/hostname: ${NAME}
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
fi

if [[ "$RESOURCE_KIND" == "vm-private-http" || "$RESOURCE_KIND" == "vm-public-http" ]]; then
  cat >>"$FILE" <<EOF
---
apiVersion: v1
kind: Service
metadata:
  name: ${NAME}-http
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/instance: vm-instance-${NAME}
    app.kubernetes.io/name: vm-instance
  ports:
    - name: http
      port: 80
      targetPort: ${HTTP_PORT}
      protocol: TCP
EOF
fi

if [[ "$RESOURCE_KIND" == "vm-private-http" ]]; then
  cat >>"$FILE" <<EOF
---
apiVersion: traefik.io/v1alpha1
kind: IngressRoute
metadata:
  name: ${NAME}-private
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  ingressClassName: traefik
  entryPoints:
    - websecure
  routes:
    - match: Host(\`${HOST}\`)
      kind: Rule
      services:
        - name: ${NAME}-http
          port: 80
  tls:
    certResolver: cloudflare
EOF
fi

if [[ "$RESOURCE_KIND" == "vm-public-http" ]]; then
  cat >>"$FILE" <<EOF
---
apiVersion: traefik.io/v1alpha1
kind: IngressRoute
metadata:
  name: ${NAME}-public
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  ingressClassName: traefik
  entryPoints:
    - web
  routes:
    - match: Host(\`${HOST}\`)
      kind: Rule
      services:
        - name: ${NAME}-http
          port: 80
EOF
fi

if [[ "$RESOURCE_KIND" == vm-* ]]; then
  {
    echo "apiVersion: kustomize.config.k8s.io/v1beta1"
    echo "kind: Kustomization"
    echo
    mapfile -t resources < <(find home-server/apps/vm/generated -maxdepth 1 -name '*.yaml' -printf '  - generated/%f\n' | sort)
    if [[ "${#resources[@]}" -eq 0 ]]; then
      echo "resources:"
      echo "  - cleanup-rbac.yaml"
    else
      echo "resources:"
      echo "  - cleanup-rbac.yaml"
      printf '%s\n' "${resources[@]}"
    fi
  } > home-server/apps/vm/kustomization.yaml
fi

echo "Generated $FILE"
