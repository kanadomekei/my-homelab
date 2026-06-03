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
IMAGE="${IMAGE:-}"
SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:-}"
INSTANCE_PROFILE="${INSTANCE_PROFILE:-ubuntu}"
INSTANCE_TYPE="${INSTANCE_TYPE:-u1.medium}"
DISK_SIZE="${DISK_SIZE:-30Gi}"
HTTP_PORT="${HTTP_PORT:-8080}"
MIN_SCALE="${MIN_SCALE:-0}"
MAX_SCALE="${MAX_SCALE:-5}"
CONTAINER_CONCURRENCY="${CONTAINER_CONCURRENCY:-10}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "name must be a Kubernetes-safe DNS label"
[[ "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "namespace must be a Kubernetes-safe DNS label"
[[ "$OWNER" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "owner must be a simple lowercase label"
[[ -n "$PURPOSE" ]] || fail "purpose is required"
[[ "$EXPIRES_AT" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}$ ]] || fail "expires_at must be yyyy-mm-dd"
[[ "$HTTP_PORT" =~ ^[0-9]+$ ]] || fail "http_port must be numeric"
[[ "$MIN_SCALE" =~ ^[0-9]+$ ]] || fail "min_scale must be numeric"
[[ "$MAX_SCALE" =~ ^[0-9]+$ ]] || fail "max_scale must be numeric"
[[ "$CONTAINER_CONCURRENCY" =~ ^[0-9]+$ ]] || fail "container_concurrency must be numeric"
[[ "$DISK_SIZE" =~ ^[0-9]+Gi$ ]] || fail "disk_size must look like 30Gi"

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
  knative-public)
    [[ -n "$IMAGE" ]] || fail "image is required for knative-public"
    [[ "$HOST" == "" || "$HOST" == "${NAME}-${NAMESPACE}.kanadome.com" ]] || fail "Knative host is fixed as <service>-<namespace>.kanadome.com"
    EXPOSURE="public"
    FILE="home-server/apps/networking/generated/${NAME}-${NAMESPACE}.yaml"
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
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: ${NAME}-public
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  ingressClassName: traefik
  rules:
    - host: ${HOST}
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: ${NAME}-http
                port:
                  number: 80
EOF
fi

if [[ "$RESOURCE_KIND" == "knative-public" ]]; then
  cat >"$FILE" <<EOF
apiVersion: serving.knative.dev/v1
kind: Service
metadata:
  name: ${NAME}
  namespace: ${NAMESPACE}
  labels:
${labels}
spec:
  template:
    metadata:
      annotations:
        autoscaling.knative.dev/min-scale: "${MIN_SCALE}"
        autoscaling.knative.dev/max-scale: "${MAX_SCALE}"
        autoscaling.knative.dev/target: "${CONTAINER_CONCURRENCY}"
    spec:
      containerConcurrency: ${CONTAINER_CONCURRENCY}
      containers:
        - image: ${IMAGE}
          ports:
            - containerPort: ${HTTP_PORT}
EOF
fi

if [[ "$RESOURCE_KIND" == vm-* ]]; then
  {
    echo "apiVersion: kustomize.config.k8s.io/v1beta1"
    echo "kind: Kustomization"
    echo
    echo "resources:"
    find home-server/apps/vm/generated -maxdepth 1 -name '*.yaml' -printf '  - generated/%f\n' | sort
  } > home-server/apps/vm/kustomization.yaml
fi

if [[ "$RESOURCE_KIND" == "knative-public" ]]; then
  mkdir -p home-server/apps/networking/generated
  {
    echo "apiVersion: kustomize.config.k8s.io/v1beta1"
    echo "kind: Kustomization"
    echo
    echo "resources:"
    find home-server/apps/networking -maxdepth 1 -name '*.yaml' ! -name 'kustomization.yaml' -printf '  - %f\n' | sort
    find home-server/apps/networking/generated -maxdepth 1 -name '*.yaml' -printf '  - generated/%f\n' | sort
  } > home-server/apps/networking/kustomization.yaml
fi

echo "Generated $FILE"
