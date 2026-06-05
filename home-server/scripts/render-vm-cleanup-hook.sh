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
        policy.cozystack.io/allow-to-apiserver: "true"
    spec:
      restartPolicy: Never
      serviceAccountName: home-vm-cleanup
      containers:
        - name: cleanup
          image: docker.io/alpine/k8s:1.34.0
          imagePullPolicy: IfNotPresent
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop:
                - ALL
            runAsNonRoot: true
            runAsUser: 65532
            runAsGroup: 65532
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

              APISERVER="https://\${KUBERNETES_SERVICE_HOST}:\${KUBERNETES_SERVICE_PORT_HTTPS:-443}"
              TOKEN="\$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"
              CACERT="/var/run/secrets/kubernetes.io/serviceaccount/ca.crt"

              k() {
                kubectl --server="\${APISERVER}" --certificate-authority="\${CACERT}" --token="\${TOKEN}" "\$@"
              }

              delete() {
                resource="\$1"
                name="\$2"
                k -n "\${NAMESPACE}" delete "\${resource}" "\${name}" --ignore-not-found=true --wait=false --request-timeout=10s \
                  || echo "warning: failed to delete \${resource}/\${name}; continuing cleanup"
              }

              delete vminstances.apps.cozystack.io "\${NAME}"
              delete vmdisks.apps.cozystack.io "\${NAME}-root"
              delete virtualmachines.kubevirt.io "vm-instance-\${NAME}"
              delete virtualmachineinstances.kubevirt.io "vm-instance-\${NAME}"
              delete datavolumes.cdi.kubevirt.io "vm-disk-\${NAME}-root"
              delete services "\${NAME}-tailscale"
              delete services "\${NAME}-http"
              delete secrets "vm-instance-\${NAME}-ssh-keys"
              delete secrets "vm-instance-\${NAME}-cloud-init"
              delete ingressroutes.traefik.io "\${NAME}"
              delete ingressroutes.traefik.io "\${NAME}-private-http"
              delete ingressroutes.traefik.io "\${NAME}-public-http"
              delete ingresses.networking.k8s.io "\${NAME}"

              echo "Remaining matching resources:"
              k -n "\${NAMESPACE}" get vmdisks.apps.cozystack.io,vminstances.apps.cozystack.io,datavolumes.cdi.kubevirt.io,virtualmachines.kubevirt.io,virtualmachineinstances.kubevirt.io,services,secrets,ingressroutes.traefik.io,ingresses.networking.k8s.io --ignore-not-found --request-timeout=10s 2>/dev/null \
                | grep -E "(^|[[:space:]/])(vm-instance-|vm-disk-)?\${NAME}($|[-[:space:]])" \
                || echo "No matching resources remain in namespace \${NAMESPACE}."
EOF

echo "Generated $FILE"
