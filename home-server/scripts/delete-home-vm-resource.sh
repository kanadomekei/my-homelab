#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

NAME="${NAME:-}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "name must be a Kubernetes-safe DNS label"

manifest="home-server/apps/vm/generated/${NAME}.yaml"

[[ -f "$manifest" ]] || fail "VM manifest not found: $manifest"

rm "$manifest"

NAME="$NAME" NAMESPACE="${NAMESPACE:-tenant-root}" bash home-server/scripts/render-vm-cleanup-hook.sh

{
  echo "apiVersion: kustomize.config.k8s.io/v1beta1"
  echo "kind: Kustomization"
  echo
  echo "resources:"
  echo "  - cleanup-rbac.yaml"
  mapfile -t resources < <(find home-server/apps/vm/generated -maxdepth 1 -name '*.yaml' -printf '  - generated/%f\n' | sort)
  if [[ "${#resources[@]}" -gt 0 ]]; then
    printf '%s\n' "${resources[@]}"
  fi
} > home-server/apps/vm/kustomization.yaml

echo "Deleted $manifest"
