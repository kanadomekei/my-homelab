#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KUBECONFIG_PATH="${KUBECONFIG:-${ROOT_DIR}/kubeconfig}"

section() {
  printf '\n## %s\n\n' "$1"
}

have() {
  command -v "$1" >/dev/null 2>&1
}

run_kubectl() {
  if ! have kubectl; then
    printf 'kubectl is not installed\n'
    return 0
  fi

  if [[ ! -f "$KUBECONFIG_PATH" ]]; then
    printf 'kubeconfig not found: %s\n' "$KUBECONFIG_PATH"
    return 0
  fi

  kubectl --kubeconfig "$KUBECONFIG_PATH" "$@" || true
}

section "StorageClasses"
run_kubectl get storageclass -o custom-columns='NAME:.metadata.name,PROVISIONER:.provisioner,DEFAULT:.metadata.annotations.storageclass\.kubernetes\.io/is-default-class,RECLAIM:.reclaimPolicy,BINDING:.volumeBindingMode,EXPANSION:.allowVolumeExpansion'

section "PVC summary by StorageClass"
python3 - "$KUBECONFIG_PATH" <<'PY'
import json
import subprocess
import sys
from collections import defaultdict

kubeconfig = sys.argv[1]
try:
    raw = subprocess.check_output(
        ["kubectl", "--kubeconfig", kubeconfig, "get", "pvc", "-A", "-o", "json"],
        text=True,
    )
except Exception as exc:
    print(f"failed to read PVCs: {exc}")
    raise SystemExit(0)

units = {
    "Ki": 1024,
    "Mi": 1024**2,
    "Gi": 1024**3,
    "Ti": 1024**4,
}

def parse_quantity(value):
    for suffix, multiplier in units.items():
        if value.endswith(suffix):
            return int(float(value[: -len(suffix)]) * multiplier)
    return int(value)

summary = defaultdict(lambda: {"count": 0, "bytes": 0})
for item in json.loads(raw).get("items", []):
    sc = item.get("spec", {}).get("storageClassName") or "<none>"
    storage = item.get("spec", {}).get("resources", {}).get("requests", {}).get("storage", "0")
    summary[sc]["count"] += 1
    summary[sc]["bytes"] += parse_quantity(storage)

print("STORAGECLASS\tPVC_COUNT\tREQUESTED")
for sc, values in sorted(summary.items()):
    print(f"{sc}\t{values['count']}\t{values['bytes'] / 1024**3:.3f}Gi")
PY

section "PVCs"
run_kubectl get pvc -A \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,STORAGECLASS:.spec.storageClassName,MODE:.spec.volumeMode,SIZE:.spec.resources.requests.storage,STATUS:.status.phase' \
  --sort-by=.metadata.namespace

section "CDI storage configuration"
run_kubectl get cdi cdi \
  -o custom-columns='NAME:.metadata.name,PHASE:.status.phase,CLONE_STRATEGY:.spec.cloneStrategyOverride,SCRATCH_CLASS:.spec.config.scratchSpaceStorageClass,MANAGED_BY:.metadata.labels.app\.kubernetes\.io/managed-by,HELMRELEASE:.metadata.labels.helm\.toolkit\.fluxcd\.io/name' \
  --ignore-not-found
run_kubectl get cdiconfig config \
  -o custom-columns='NAME:.metadata.name,STATUS_SCRATCH_CLASS:.status.scratchSpaceStorageClass' \
  --ignore-not-found
run_kubectl get storageprofile \
  -o custom-columns='NAME:.metadata.name,PROVISIONER:.status.provisioner,CLONE:.status.cloneStrategy' \
  --ignore-not-found

section "Rook/Ceph GitOps state"
run_kubectl get namespace rook-ceph
run_kubectl get helmrelease -n rook-ceph rook-ceph rook-ceph-cluster \
  -o custom-columns='NAME:.metadata.name,SUSPEND:.spec.suspend,READY:.status.conditions[?(@.type=="Ready")].status,REASON:.status.conditions[?(@.type=="Ready")].reason'
run_kubectl get pods -n rook-ceph

section "Rook/Ceph CRDs"
if run_kubectl get crd | grep -E 'rook\.io|ceph\.rook\.io'; then
  true
else
  printf 'No Rook/Ceph CRDs found. The suspended PoC has not installed Rook yet.\n'
fi

section "Cozystack and LINSTOR CRDs"
run_kubectl get crd | grep -E 'cozystack|linstor|piraeus' || true

section "Repository references to reduce"
if have rg; then
  rg -n \
    --hidden \
    --glob '!.git' \
    --glob '!secrets.yaml' \
    --glob '!secrets.encrypted.yaml' \
    --glob '!*.enc.yaml' \
    --glob '!*.encrypted' \
    'apps\.cozystack\.io|tenant-root|svc\.cozy\.local|cozy\.local|linstor|cozystack' \
    "$ROOT_DIR/home-server" || true
else
  printf 'rg is not installed\n'
fi
