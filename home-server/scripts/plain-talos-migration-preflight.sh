#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KUBECONFIG_PATH="${KUBECONFIG:-${ROOT_DIR}/kubeconfig}"
TALOSCONFIG_PATH="${TALOSCONFIG:-${ROOT_DIR}/talosconfig}"
TALOS_ENDPOINT="${TALOS_ENDPOINT:-192.168.11.10}"
TALOS_NODES="${TALOS_NODES:-192.168.11.10 192.168.11.3 192.168.11.11}"
EXPECTED_OSD_PARTITION="${EXPECTED_OSD_PARTITION:-nvme0n1p5}"
EXPECTED_CURRENT_LABEL="${EXPECTED_CURRENT_LABEL:-r-linstor-data}"
STRICT="${STRICT:-false}"

failures=0
warnings=0

section() {
  printf '\n## %s\n\n' "$1"
}

pass() {
  printf '[PASS] %s\n' "$1"
}

warn() {
  warnings=$((warnings + 1))
  printf '[WARN] %s\n' "$1"
}

fail() {
  failures=$((failures + 1))
  printf '[FAIL] %s\n' "$1"
}

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    fail "missing command: $1"
    return 1
  fi
}

section "Plain Talos Migration Preflight"
printf 'This script is read-only. It does not mutate Talos, Kubernetes, LINSTOR, or Ceph.\n'
printf 'Repository: %s\n' "$ROOT_DIR"
printf 'Kubeconfig: %s\n' "$KUBECONFIG_PATH"
printf 'Talosconfig: %s\n' "$TALOSCONFIG_PATH"
printf 'Talos endpoint: %s\n' "$TALOS_ENDPOINT"
printf 'Talos nodes: %s\n' "$TALOS_NODES"

section "Tooling"
need_cmd kubectl || true
need_cmd talosctl || true
need_cmd python3 || true

if [[ -f "$KUBECONFIG_PATH" ]]; then
  pass "kubeconfig exists"
else
  fail "kubeconfig not found: $KUBECONFIG_PATH"
fi

if [[ -f "$TALOSCONFIG_PATH" ]]; then
  pass "talosconfig exists"
else
  fail "talosconfig not found: $TALOSCONFIG_PATH"
fi

section "Future Overlay Render Gate"
if home-server/scripts/validate-plain-cluster-bootstrap.sh; then
  pass "plain Talos future overlay renders without legacy Cozystack/LINSTOR assumptions"
else
  fail "plain Talos future overlay validation failed"
fi

section "Live Cutover Gate"
if KUBECONFIG="$KUBECONFIG_PATH" home-server/scripts/ceph-cutover-gate.sh; then
  pass "live cutover gate has no FAIL results"
else
  warn "live cutover gate still reports blockers; this is expected until active PVCs, CDI, and Cozystack ownership are migrated"
fi

section "Talos OSD Candidate Inventory"
all_osd_candidates_present=true
all_osd_candidates_still_linstor=true

for node in $TALOS_NODES; do
  printf '\n### %s\n\n' "$node"
  if ! output="$(talosctl --talosconfig "$TALOSCONFIG_PATH" -e "$TALOS_ENDPOINT" -n "$node" get discoveredvolumes 2>&1)"; then
    printf '%s\n' "$output"
    fail "could not read Talos discoveredvolumes from $node"
    all_osd_candidates_present=false
    all_osd_candidates_still_linstor=false
    continue
  fi

  printf '%s\n' "$output" | awk -v part="$EXPECTED_OSD_PARTITION" '$0 ~ part {print}'

  if printf '%s\n' "$output" | grep -Eq "[[:space:]]${EXPECTED_OSD_PARTITION}[[:space:]]"; then
    pass "$node has expected OSD candidate partition $EXPECTED_OSD_PARTITION"
  else
    fail "$node is missing expected OSD candidate partition $EXPECTED_OSD_PARTITION"
    all_osd_candidates_present=false
  fi

  if printf '%s\n' "$output" | grep -Eq "[[:space:]]${EXPECTED_OSD_PARTITION}[[:space:]].*zfs.*${EXPECTED_CURRENT_LABEL}"; then
    warn "$node candidate is still ZFS/$EXPECTED_CURRENT_LABEL and must not be used by Ceph before LINSTOR data migration or discard"
  else
    all_osd_candidates_still_linstor=false
  fi
done

section "Decision"
if [[ "$all_osd_candidates_present" == "true" ]]; then
  pass "production OSD candidate is selected: each node's $EXPECTED_OSD_PARTITION after LINSTOR retirement"
else
  fail "production OSD candidate set is incomplete"
fi

if [[ "$all_osd_candidates_still_linstor" == "true" ]]; then
  warn "selected OSD candidates are not yet disposable; destructive rebuild remains gated"
else
  warn "selected OSD candidates no longer all look like LINSTOR/ZFS; manually review before any wipe"
fi

section "Summary"
printf 'failures=%s warnings=%s\n' "$failures" "$warnings"

if [[ "$STRICT" == "true" && "$failures" -gt 0 ]]; then
  exit 1
fi
