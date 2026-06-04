#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

NAME="${NAME:-}"

[[ "$NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "name must be a Kubernetes-safe DNS label"

hook="home-server/apps/vm/generated/cleanup-${NAME}.yaml"

if [[ ! -f "$hook" ]]; then
  echo "Cleanup hook manifest not found: $hook"
  echo "changed=false" >>"${GITHUB_OUTPUT:-/dev/null}"
  exit 0
fi

rm "$hook"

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

echo "Removed $hook"
echo "changed=true" >>"${GITHUB_OUTPUT:-/dev/null}"
