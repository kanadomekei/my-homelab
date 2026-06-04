#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

info() {
  echo "::notice::$1"
}

NAME="${NAME:-}"
NAMESPACE="${NAMESPACE:-tenant-root}"
DRY_RUN="${DRY_RUN:-true}"
WAIT_ARGOCD_SYNC="${WAIT_ARGOCD_SYNC:-true}"
ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
ARGOCD_APPLICATION="${ARGOCD_APPLICATION:-cozystack-apps-vm}"
ARGOCD_TIMEOUT_SECONDS="${ARGOCD_TIMEOUT_SECONDS:-600}"
TAILSCALE_NAMESPACE="${TAILSCALE_NAMESPACE:-tailscale}"
KUBECTL_REQUEST_TIMEOUT="${KUBECTL_REQUEST_TIMEOUT:-30s}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "NAME must be a Kubernetes-safe DNS label"
[[ "$NAMESPACE" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "NAMESPACE must be a Kubernetes-safe DNS label"
[[ "$DRY_RUN" == "true" || "$DRY_RUN" == "false" ]] || fail "DRY_RUN must be true or false"
[[ "$WAIT_ARGOCD_SYNC" == "true" || "$WAIT_ARGOCD_SYNC" == "false" ]] || fail "WAIT_ARGOCD_SYNC must be true or false"
[[ "$ARGOCD_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || fail "ARGOCD_TIMEOUT_SECONDS must be numeric"

command -v kubectl >/dev/null || fail "kubectl is required"

kubectl_args=()
if [[ -n "${KUBECONFIG:-}" ]]; then
  kubectl_args+=(--kubeconfig "$KUBECONFIG")
fi
kubectl_args+=(--request-timeout "$KUBECTL_REQUEST_TIMEOUT")

k() {
  kubectl "${kubectl_args[@]}" "$@"
}

resource_exists() {
  k -n "$1" get "$2" "$3" >/dev/null 2>&1
}

delete_resource() {
  local namespace="$1"
  local kind="$2"
  local name="$3"

  if ! resource_exists "$namespace" "$kind" "$name"; then
    return
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "would delete ${namespace} ${kind}/${name}"
  else
    echo "deleting ${namespace} ${kind}/${name}"
    k -n "$namespace" delete "$kind" "$name" --ignore-not-found=true
  fi
}

wait_for_argocd_sync() {
  local start now sync health
  start="$(date +%s)"

  info "Waiting for ${ARGOCD_NAMESPACE}/${ARGOCD_APPLICATION} to be Synced before cleanup."
  while true; do
    sync="$(k -n "$ARGOCD_NAMESPACE" get application "$ARGOCD_APPLICATION" -o jsonpath='{.status.sync.status}' 2>/dev/null || true)"
    health="$(k -n "$ARGOCD_NAMESPACE" get application "$ARGOCD_APPLICATION" -o jsonpath='{.status.health.status}' 2>/dev/null || true)"
    if [[ "$sync" == "Synced" && "$health" == "Healthy" ]]; then
      info "${ARGOCD_APPLICATION} is Synced/Healthy."
      return
    fi

    now="$(date +%s)"
    if (( now - start >= ARGOCD_TIMEOUT_SECONDS )); then
      fail "Timed out waiting for ${ARGOCD_APPLICATION}; last status: sync=${sync:-unknown} health=${health:-unknown}"
    fi
    sleep 10
  done
}

if [[ "$WAIT_ARGOCD_SYNC" == "true" ]]; then
  wait_for_argocd_sync
fi

echo "Checking live VM resources for ${NAMESPACE}/${NAME}"

# Cozystack VMInstance path.
delete_resource "$NAMESPACE" vminstance "$NAME"
delete_resource "$NAMESPACE" vmdisk "${NAME}-root"
delete_resource "$NAMESPACE" virtualmachine "vm-instance-${NAME}"
delete_resource "$NAMESPACE" virtualmachineinstance "vm-instance-${NAME}"
delete_resource "$NAMESPACE" service "${NAME}-tailscale"
delete_resource "$NAMESPACE" service "${NAME}-http"
delete_resource "$NAMESPACE" ingressroute "${NAME}"
delete_resource "$NAMESPACE" ingressroute "${NAME}-private-http"
delete_resource "$NAMESPACE" ingressroute "${NAME}-public-http"
delete_resource "$NAMESPACE" ingress "$NAME"

# Direct KubeVirt Kairos path.
delete_resource "$NAMESPACE" datavolume "vm-disk-${NAME}-root"
delete_resource "$NAMESPACE" secret "vm-instance-${NAME}-ssh-keys"
delete_resource "$NAMESPACE" secret "vm-instance-${NAME}-cloud-init"

# Tailscale Operator creates helper Services in its own namespace with a
# generated suffix. They are normally removed by owner references, but stale
# helpers are reported here and optionally removed by name match.
if k get namespace "$TAILSCALE_NAMESPACE" >/dev/null 2>&1; then
  mapfile -t ts_services < <(k -n "$TAILSCALE_NAMESPACE" get svc -o name 2>/dev/null | grep -E "^service/ts-${NAME}(-|$)" || true)
  for service_name in "${ts_services[@]}"; do
    service_name="${service_name#service/}"
    if [[ "$DRY_RUN" == "true" ]]; then
      echo "would delete ${TAILSCALE_NAMESPACE} service/${service_name}"
    else
      echo "deleting ${TAILSCALE_NAMESPACE} service/${service_name}"
      k -n "$TAILSCALE_NAMESPACE" delete service "$service_name" --ignore-not-found=true
    fi
  done
fi

echo
echo "Remaining matching resources:"
remaining="$(
  {
    k -n "$NAMESPACE" get vmdisk,vminstance,datavolume,virtualmachine,virtualmachineinstance,service,secret,ingressroute,ingress --ignore-not-found 2>/dev/null || true
    if k get namespace "$TAILSCALE_NAMESPACE" >/dev/null 2>&1; then
      k -n "$TAILSCALE_NAMESPACE" get service --ignore-not-found 2>/dev/null || true
    fi
  } | grep -E "(^|[[:space:]/])(vm-instance-|vm-disk-)?${NAME}($|[-[:space:]])" || true
)"

if [[ -n "$remaining" ]]; then
  echo "$remaining"
  if [[ "$DRY_RUN" == "false" ]]; then
    fail "Some matching resources still remain after cleanup."
  fi
else
  echo "No matching live resources remain."
fi
