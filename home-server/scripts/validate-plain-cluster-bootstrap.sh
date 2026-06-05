#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OVERLAY="${1:-home-server/clusters/plain-talos}"
OVERLAY_PATH="${ROOT_DIR}/${OVERLAY}"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required" >&2
  exit 2
fi

if [[ ! -d "$OVERLAY_PATH" ]]; then
  echo "overlay not found: $OVERLAY_PATH" >&2
  exit 2
fi

rendered="$(mktemp)"
trap 'rm -f "$rendered"' EXIT

kubectl kustomize "$OVERLAY_PATH" >"$rendered"

echo "Rendered $OVERLAY"
echo

forbidden=(
  'apps\.cozystack\.io'
  'cozystack\.io'
  'tenant-root'
  'svc\.cozy\.local'
  'cozy\.local'
  'linstor\.csi\.linbit\.com'
  'storageClassName: replicated'
  'storageClassName: local'
  'storageClass: replicated'
  'storageClass: local'
)

failed=false
for pattern in "${forbidden[@]}"; do
  match_file="$(mktemp)"
  if grep -En "$pattern" "$rendered" >"$match_file"; then
    echo "[FAIL] forbidden pattern found: $pattern"
    cat "$match_file"
    failed=true
  else
    echo "[PASS] forbidden pattern absent: $pattern"
  fi
  rm -f "$match_file"
done

echo
if grep -Eq 'scratchSpaceStorageClass: ceph-block' "$rendered"; then
  echo "[PASS] CDI scratchSpaceStorageClass is ceph-block"
else
  echo "[FAIL] CDI scratchSpaceStorageClass is not rendered as ceph-block"
  failed=true
fi

if grep -Eq 'name: ceph-block' "$rendered"; then
  echo "[PASS] ceph-block target value is rendered"
else
  echo "[FAIL] ceph-block target value is not rendered"
  failed=true
fi

if [[ "$failed" == true ]]; then
  exit 1
fi
