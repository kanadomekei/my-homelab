#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KUBECONFIG_PATH="${KUBECONFIG:-${ROOT_DIR}/kubeconfig}"
TALOSCONFIG_PATH="${TALOSCONFIG:-${ROOT_DIR}/talosconfig}"
TALOS_ENDPOINT="${TALOS_ENDPOINT:-192.168.11.10}"
TALOS_NODES="${TALOS_NODES:-192.168.11.10 192.168.11.3 192.168.11.11}"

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

section "Repository references"

if have rg; then
  rg -n \
    --hidden \
    --glob '!.git' \
    --glob '!secrets.yaml' \
    --glob '!secrets.encrypted.yaml' \
    --glob '!*.enc.yaml' \
    --glob '!*.encrypted' \
    'apps\.cozystack\.io|tenant-root|svc\.cozy\.local|cozy\.local|linstor|cozystack' \
    "$ROOT_DIR/home-server" "$ROOT_DIR/nodes" "$ROOT_DIR/templates" || true
else
  printf 'rg is not installed\n'
fi

section "StorageClasses"
run_kubectl get storageclass -o wide

section "PVCs"
run_kubectl get pvc -A \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,STORAGECLASS:.spec.storageClassName,VOLUME:.spec.volumeName,MODE:.spec.volumeMode,SIZE:.spec.resources.requests.storage,STATUS:.status.phase' \
  --sort-by=.metadata.namespace

section "Cozystack CRDs"
run_kubectl get crd -o name | grep -E 'cozystack|apps.cozystack|backups.cozystack|dashboard' || true

section "Cozystack API resources"
run_kubectl api-resources | grep -E 'cozystack|apps.cozystack|backups.cozystack|dashboard' || true

section "Cozystack app resources"
for resource in \
  vminstances.apps.cozystack.io \
  vmdisks.apps.cozystack.io \
  buckets.apps.cozystack.io \
  kuberneteses.apps.cozystack.io \
  monitorings.apps.cozystack.io \
  ingresses.apps.cozystack.io \
  tenants.apps.cozystack.io
do
  printf '\n### %s\n\n' "$resource"
  run_kubectl get "$resource" -A -o wide
done

section "Cluster namespaces with Cozystack assumptions"
run_kubectl get namespace | grep -E 'tenant-root|cozy|cozystack|linstor|piraeus|rook|garage|traefik|argocd|observability' || true

section "KubeVirt resources"
run_kubectl get vm,vmi -A -o wide

section "CDI DataVolumes"
run_kubectl get datavolume -A -o wide

section "Talos discovered r-linstor-data volumes"
if have talosctl && [[ -f "$TALOSCONFIG_PATH" ]]; then
  for node in $TALOS_NODES; do
    printf '\n### %s\n\n' "$node"
    talosctl --talosconfig "$TALOSCONFIG_PATH" \
      -e "$TALOS_ENDPOINT" \
      -n "$node" \
      get discoveredvolume nvme0n1p5 -o yaml | grep -E 'dev_path|name: nvme0n1p5|partition_label|pretty_size|size:|zfs|label:' || true
  done
else
  printf 'talosctl or talosconfig is not available\n'
fi

section "Suggested next checks"
cat <<'TEXT'
- Replace new VM work with direct KubeVirt manifests.
- Keep Rook/Ceph PoC HelmReleases suspended until a disposable target exists.
- Do not use /dev/nvme0n1p5 as a Ceph OSD until LINSTOR is retired.
- Remove hardcoded *.svc.cozy.local references from new manifests.
- Move new workloads away from tenant-root when practical.
TEXT
