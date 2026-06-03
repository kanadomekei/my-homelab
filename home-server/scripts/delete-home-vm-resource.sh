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

echo "Deleted $manifest"
