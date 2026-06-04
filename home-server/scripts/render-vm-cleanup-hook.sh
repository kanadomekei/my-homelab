#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "NAME must be a Kubernetes-safe DNS label"
[[ "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "NAMESPACE must be a Kubernetes-safe DNS label"

FILE="home-server/apps/vm/generated/cleanup-${NAME}.yaml"
mkdir -p "$(dirname "$FILE")"

cat >"$FILE" <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: cleanup-${NAME}
  namespace: ${NAMESPACE}
  labels:
    kanadome.com/managed-by: home-platform
    kanadome.com/component: vm-cleanup
    kanadome.com/cleanup-target: ${NAME}
  annotations:
    argocd.argoproj.io/hook: PostSync
    argocd.argoproj.io/hook-delete-policy: BeforeHookCreation,HookSucceeded
spec:
  backoffLimit: 1
  ttlSecondsAfterFinished: 300
  template:
    metadata:
      labels:
        kanadome.com/managed-by: home-platform
        kanadome.com/component: vm-cleanup
        kanadome.com/cleanup-target: ${NAME}
    spec:
      restartPolicy: Never
      serviceAccountName: home-vm-cleanup
      containers:
        - name: cleanup
          image: bitnami/kubectl:1.34
          imagePullPolicy: IfNotPresent
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop:
                - ALL
            runAsNonRoot: true
            seccompProfile:
              type: RuntimeDefault
          env:
            - name: NAME
              value: ${NAME}
            - name: NAMESPACE
              value: ${NAMESPACE}
          command:
            - sh
            - -ceu
            - |
              echo "Cleaning residual VM resources for \${NAMESPACE}/\${NAME}"

              delete() {
                kind="\$1"
                name="\$2"
                kubectl -n "\${NAMESPACE}" delete "\${kind}" "\${name}" --ignore-not-found=true --wait=false
              }

              delete vminstance "\${NAME}"
              delete vmdisk "\${NAME}-root"
              delete virtualmachine "vm-instance-\${NAME}"
              delete virtualmachineinstance "vm-instance-\${NAME}"
              delete datavolume "vm-disk-\${NAME}-root"
              delete service "\${NAME}-tailscale"
              delete service "\${NAME}-http"
              delete secret "vm-instance-\${NAME}-ssh-keys"
              delete secret "vm-instance-\${NAME}-cloud-init"
              delete ingressroute "\${NAME}"
              delete ingressroute "\${NAME}-private-http"
              delete ingressroute "\${NAME}-public-http"
              delete ingress "\${NAME}"

              echo "Remaining matching resources:"
              kubectl -n "\${NAMESPACE}" get vmdisk,vminstance,datavolume,virtualmachine,virtualmachineinstance,service,secret,ingressroute,ingress --ignore-not-found 2>/dev/null \
                | grep -E "(^|[[:space:]/])(vm-instance-|vm-disk-)?\${NAME}($|[-[:space:]])" \
                || echo "No matching tenant-root resources remain."
EOF

echo "Generated $FILE"
