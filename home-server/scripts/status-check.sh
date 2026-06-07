#!/usr/bin/env bash
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MODE="${1:-daily}"

export KUBECONFIG="${KUBECONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/kube/kubeconfig}"
export TALOSCONFIG="${TALOSCONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/talosconfig}"

failed=false

pass() {
	printf '[PASS] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	failed=true
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

section() {
	printf '\n== %s ==\n' "$1"
}

same_ready_count() {
	local value="$1"
	local ready="${value%/*}"
	local desired="${value#*/}"
	[[ "$ready" =~ ^[0-9]+$ && "$desired" =~ ^[0-9]+$ && "$desired" -gt 0 && "$ready" -eq "$desired" ]]
}

run_capture() {
	local output
	if ! output="$("$@" 2>&1)"; then
		printf '%s\n' "$output"
		return 1
	fi
	printf '%s\n' "$output"
}

check_kubernetes() {
	section "Kubernetes"

	local not_ready
	not_ready="$(kubectl get nodes --no-headers | awk '$2 !~ /(^|,)Ready($|,)/ {print $1":"$2}')"
	if [[ -z "$not_ready" ]]; then
		pass "all nodes are Ready"
	else
		fail "not-ready nodes: $not_ready"
	fi

	local bad_pods
	bad_pods="$(
		kubectl get pods -A --no-headers \
			--field-selector=status.phase!=Running,status.phase!=Succeeded \
			2>/dev/null | awk '{print $1"/"$2":"$4}'
	)"
	if [[ -z "$bad_pods" ]]; then
		pass "no Pending/Failed/Unknown pods"
	else
		fail "non-running pods found: $bad_pods"
	fi

	for ds in cilium cilium-envoy kube-proxy; do
		local desired ready namespace
		namespace="kube-system"
		desired="$(kubectl -n "$namespace" get ds "$ds" -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null || true)"
		ready="$(kubectl -n "$namespace" get ds "$ds" -o jsonpath='{.status.numberReady}' 2>/dev/null || true)"
		if [[ -n "$desired" && "$desired" == "$ready" ]]; then
			pass "daemonset $namespace/$ds ready $ready/$desired"
		else
			fail "daemonset $namespace/$ds ready ${ready:-missing}/${desired:-missing}"
		fi
	done
}

check_flux() {
	section "Flux"

	local not_ready
	not_ready="$(flux get kustomizations --status-selector ready=false 2>/dev/null | awk 'NR > 1 {print}')"
	if [[ -z "$not_ready" ]]; then
		pass "all Flux Kustomizations are Ready"
	else
		fail "Flux Kustomizations not Ready: $not_ready"
	fi

	not_ready="$(flux get helmreleases --all-namespaces --status-selector ready=false 2>/dev/null | awk 'NR > 1 {print}')"
	if [[ -z "$not_ready" ]]; then
		pass "all Flux HelmReleases are Ready"
	else
		fail "Flux HelmReleases not Ready: $not_ready"
	fi
}

check_ceph() {
	section "Rook/Ceph"

	local health
	health="$(kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status 2>/dev/null || true)"
	if grep -q 'health: HEALTH_OK' <<<"$health"; then
		pass "Ceph health is HEALTH_OK"
	else
		fail "Ceph health is not HEALTH_OK"
		printf '%s\n' "$health"
	fi
}

check_vault() {
	section "Vault"

	local pods
	pods="$(kubectl -n vault get pods --no-headers 2>/dev/null | awk '$2 != "1/1" || $3 != "Running" {print $1":"$2":"$3}')"
	if [[ -z "$pods" ]]; then
		pass "Vault pods are Running"
	else
		fail "Vault pods not healthy: $pods"
	fi

	local pod sealed
	for pod in vault-0 vault-1 vault-2; do
		sealed="$(kubectl -n vault exec "$pod" -- vault status -format=json 2>/dev/null | jq -r '.sealed' 2>/dev/null || true)"
		if [[ "$sealed" == "false" ]]; then
			pass "$pod is unsealed"
		else
			fail "$pod sealed status is ${sealed:-unknown}"
		fi
	done
}

check_velero() {
	section "Velero"

	local velero_ready node_agent_ready bsl_phase disabled_schedules
	velero_ready="$(kubectl -n velero get deploy velero -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$velero_ready"; then
		pass "Velero deployment ready $velero_ready"
	else
		fail "Velero deployment ready ${velero_ready:-missing}"
	fi

	node_agent_ready="$(kubectl -n velero get ds node-agent -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>/dev/null || true)"
	if same_ready_count "$node_agent_ready"; then
		pass "Velero node-agent ready $node_agent_ready"
	else
		fail "Velero node-agent ready ${node_agent_ready:-missing}"
	fi

	bsl_phase="$(kubectl -n velero get backupstoragelocation r2 -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$bsl_phase" == "Available" ]]; then
		pass "BackupStorageLocation/r2 is Available"
	else
		fail "BackupStorageLocation/r2 phase is ${bsl_phase:-missing}"
	fi

	disabled_schedules="$(kubectl -n velero get schedules -o jsonpath='{range .items[?(@.spec.paused==true)]}{.metadata.name}{"\n"}{end}' 2>/dev/null)"
	if [[ -z "$disabled_schedules" ]]; then
		pass "Velero schedules are enabled"
	else
		fail "paused Velero schedules: $disabled_schedules"
	fi

	local latest_failed
	latest_failed="$(
		kubectl -n velero get backup \
			--sort-by=.metadata.creationTimestamp \
			-o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.phase}{"\n"}{end}' 2>/dev/null |
			tail -20 |
			awk '$2 != "Completed" {print $1":"$2}'
	)"
	if [[ -z "$latest_failed" ]]; then
		pass "latest Velero backups are Completed"
	else
		fail "latest Velero backups not Completed: $latest_failed"
	fi
}

check_snapshots() {
	section "CSI Snapshots"

	local available vsc
	available="$(kubectl -n kube-system get deploy snapshot-controller -o jsonpath='{.status.availableReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$available"; then
		pass "snapshot-controller available $available"
	else
		fail "snapshot-controller available ${available:-missing}"
	fi

	vsc="$(kubectl get volumesnapshotclass ceph-block -o name 2>/dev/null || true)"
	if [[ "$vsc" == "volumesnapshotclass.snapshot.storage.k8s.io/ceph-block" ]]; then
		pass "VolumeSnapshotClass/ceph-block exists"
	else
		fail "VolumeSnapshotClass/ceph-block is missing"
	fi
}

check_virtualization() {
	section "Virtualization"

	local kubevirt_phase cdi_phase runtimeclass missing_devices
	kubevirt_phase="$(kubectl -n kubevirt get kubevirt kubevirt -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$kubevirt_phase" == "Deployed" ]]; then
		pass "KubeVirt is Deployed"
	else
		fail "KubeVirt phase is ${kubevirt_phase:-missing}"
	fi

	cdi_phase="$(kubectl -n cdi get cdi cdi -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$cdi_phase" == "Deployed" ]]; then
		pass "CDI is Deployed"
	else
		fail "CDI phase is ${cdi_phase:-missing}"
	fi

	runtimeclass="$(kubectl get runtimeclass kata -o name 2>/dev/null || true)"
	if [[ "$runtimeclass" == "runtimeclass.node.k8s.io/kata" ]]; then
		pass "RuntimeClass/kata exists"
	else
		fail "RuntimeClass/kata is missing"
	fi

	missing_devices="$(
		kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.allocatable.devices\.kubevirt\.io/kvm}{" "}{.status.allocatable.devices\.kubevirt\.io/tun}{" "}{.status.allocatable.devices\.kubevirt\.io/vhost-net}{"\n"}{end}' |
			awk '$2 == "" || $3 == "" || $4 == "" {print $1}'
	)"
	if [[ -z "$missing_devices" ]]; then
		pass "all nodes advertise KubeVirt kvm/tun/vhost-net devices"
	else
		fail "nodes missing KubeVirt devices: $missing_devices"
	fi
}

check_public_endpoints() {
	section "Public endpoints"

	local url code
	for url in \
		https://kite.kanadome.com \
		https://hubble.kanadome.com \
		https://ceph.kanadome.com \
		https://flux.kanadome.com \
		https://kubevirt-manager.kanadome.com; do
		code="$(
			curl -k -sS \
				--retry 3 \
				--retry-delay 2 \
				--connect-timeout 8 \
				-o /dev/null \
				-w '%{http_code}' \
				"$url" || true
		)"
		if [[ "$code" == "200" ]]; then
			pass "$url returned 200"
		else
			fail "$url returned ${code:-curl-error}"
		fi
	done
}

check_rebuild_tabletop_inputs() {
	section "Rebuild tabletop inputs"

	for path in \
		"${ROOT_DIR}/.local/plain-talos-rebuild/kube/kubeconfig" \
		"${ROOT_DIR}/.local/plain-talos-rebuild/talosconfig" \
		"${ROOT_DIR}/.local/vault-init.json"; do
		if [[ -f "$path" ]]; then
			pass "$path exists"
		else
			fail "$path is missing"
		fi
	done

	if compgen -G "${ROOT_DIR}/.local/vault-snapshots/*.snap" >/dev/null; then
		pass "local Vault Raft snapshots exist"
	else
		fail "no local Vault Raft snapshots found"
	fi
}

check_restore_drill_evidence() {
	section "Restore drill evidence"

	if python "${ROOT_DIR}/home-server/scripts/restore-drill-status.py"; then
		pass "restore drill evidence is current"
	else
		fail "restore drill evidence check failed"
	fi
}

check_vault_recovery_material() {
	section "Vault recovery material"

	if python "${ROOT_DIR}/home-server/scripts/vault-material-status.py"; then
		pass "Vault recovery material handling is valid"
	else
		fail "Vault recovery material check failed"
	fi
}

check_monitoring_runtime() {
	section "Monitoring runtime"

	if python "${ROOT_DIR}/home-server/scripts/monitoring-status.py"; then
		pass "monitoring runtime checks passed"
	else
		fail "monitoring runtime check failed"
	fi
}

usage() {
	cat <<EOF
Usage: $0 [daily|weekly|quarterly]

daily      Kubernetes, Flux, Ceph, Vault, Velero, snapshots, virtualization
weekly     daily checks plus public endpoints and Cloudflare tunnel inventory
quarterly  weekly checks plus local rebuild tabletop inputs
EOF
}

case "$MODE" in
daily | weekly | quarterly) ;;
-h | --help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac

require_command kubectl
require_command flux
require_command jq

if [[ "$MODE" == "weekly" || "$MODE" == "quarterly" ]]; then
	require_command curl
	require_command python
fi

if [[ "$failed" == false ]]; then
	check_kubernetes
	check_flux
	check_ceph
	check_vault
	check_velero
	check_snapshots
	check_virtualization

	if [[ "$MODE" == "weekly" || "$MODE" == "quarterly" ]]; then
		check_public_endpoints
		check_monitoring_runtime
		section "Cloudflare inventory"
		if run_capture python "${ROOT_DIR}/home-server/scripts/cloudflare-inventory.py"; then
			pass "Cloudflare inventory matches expected ingress"
		else
			fail "Cloudflare inventory check failed"
		fi
	fi

	if [[ "$MODE" == "quarterly" ]]; then
		check_restore_drill_evidence
		check_vault_recovery_material
		check_rebuild_tabletop_inputs
	fi
fi

if [[ "$failed" == true ]]; then
	exit 1
fi

printf '\n[PASS] %s status check completed\n' "$MODE"
