#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${COMPUTEINSTANCE_LIFECYCLE_NAMESPACE:-vm-workloads}"
NAME="${COMPUTEINSTANCE_LIFECYCLE_NAME:-debian-12-lan}"
ACTION="${COMPUTEINSTANCE_LIFECYCLE_ACTION:-status}"
SIZE="${COMPUTEINSTANCE_LIFECYCLE_SIZE:-}"
ROOT_SIZE="${COMPUTEINSTANCE_LIFECYCLE_ROOT_SIZE:-}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_LIFECYCLE_WAIT_TIMEOUT:-10m}"
SSH_CHECK="${COMPUTEINSTANCE_LIFECYCLE_SSH_CHECK:-true}"
SSH_KEY="${COMPUTEINSTANCE_LIFECYCLE_SSH_KEY:-$HOME/.ssh/id_ed25519}"
SSH_TIMEOUT_SECONDS="${COMPUTEINSTANCE_LIFECYCLE_SSH_TIMEOUT_SECONDS:-600}"
REQUIRE_RESTART_REQUIRED="${COMPUTEINSTANCE_LIFECYCLE_REQUIRE_RESTART_REQUIRED:-false}"

section() {
	printf '\n== %s ==\n' "$1"
}

pass() {
	printf '[PASS] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

jsonpath() {
	kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" -o "jsonpath=$1" 2>/dev/null || true
}

restart_required() {
	jsonpath '{.status.restartRequired}'
}

wait_for_resource() {
	local resource="$1"
	local seconds="$2"

	for _ in $(seq 1 "$seconds"); do
		if kubectl -n "$NAMESPACE" get "$resource" >/dev/null 2>&1; then
			return 0
		fi
		sleep 1
	done

	fail "$resource was not created in namespace $NAMESPACE"
}

wait_for_restart_clear() {
	local seconds="$1"
	local value

	for _ in $(seq 1 "$seconds"); do
		value="$(restart_required)"
		if [[ "$value" == "false" || -z "$value" ]]; then
			return 0
		fi
		sleep 1
	done

	fail "ComputeInstance/${NAME} still reports restartRequired=$(restart_required)"
}

print_status() {
	kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" -o wide
	kubectl -n "$NAMESPACE" get "vm/${NAME}" -o wide 2>/dev/null || true
	kubectl -n "$NAMESPACE" get "vmi/${NAME}" -o wide 2>/dev/null || true
}

wait_started() {
	wait_for_resource "vmi/${NAME}" 600
	kubectl -n "$NAMESPACE" wait "vmi/${NAME}" \
		--for=condition=Ready \
		--timeout="$WAIT_TIMEOUT"
	pass "VirtualMachineInstance/${NAME} is Ready"
}

wait_stopped() {
	if kubectl -n "$NAMESPACE" get "vmi/${NAME}" >/dev/null 2>&1; then
		kubectl -n "$NAMESPACE" wait "vmi/${NAME}" \
			--for=delete \
			--timeout="$WAIT_TIMEOUT"
	fi
	pass "VirtualMachineInstance/${NAME} is absent"
}

patch_power() {
	local power="$1"

	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p "{\"spec\":{\"power\":\"${power}\"}}"
}

start_instance() {
	section "Start ComputeInstance"
	patch_power Running
	wait_started
	wait_for_restart_clear 120
	check_ssh
}

stop_instance() {
	section "Stop ComputeInstance"
	patch_power Stopped
	wait_stopped
}

planned_restart() {
	local required

	section "Planned Restart"
	required="$(restart_required)"
	if [[ "$REQUIRE_RESTART_REQUIRED" == "true" && "$required" != "true" ]]; then
		fail "ComputeInstance/${NAME} restartRequired=${required:-missing}, expected true"
	fi

	patch_power Stopped
	wait_stopped
	patch_power Running
	wait_started
	wait_for_restart_clear 120
	check_ssh
	pass "planned restart completed"
}

resize_instance() {
	local existing_root_pvc patch

	if [[ -z "$SIZE" && -z "$ROOT_SIZE" ]]; then
		fail "set COMPUTEINSTANCE_LIFECYCLE_SIZE and/or COMPUTEINSTANCE_LIFECYCLE_ROOT_SIZE"
	fi
	case "$SIZE" in
	"" | small | medium | large) ;;
	*) fail "COMPUTEINSTANCE_LIFECYCLE_SIZE must be small, medium, or large" ;;
	esac

	existing_root_pvc="$(jsonpath '{.spec.storage.existingRootPVC}')"
	if [[ -n "$ROOT_SIZE" && -n "$existing_root_pvc" ]]; then
		fail "root size is not managed for existingRootPVC=${existing_root_pvc}; resize the PVC explicitly after a separate plan"
	fi

	section "Stopped Resize"
	stop_instance

	patch="$(
		jq -cn \
			--arg size "$SIZE" \
			--arg root "$ROOT_SIZE" '
			{spec:{}} |
			if $size != "" then .spec.size = $size else . end |
			if $root != "" then .spec.storage.root = $root else . end
			'
	)"
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p "$patch"
	pass "ComputeInstance/${NAME} patched for size=${SIZE:-unchanged} root=${ROOT_SIZE:-unchanged}"

	patch_power Running
	wait_started
	wait_for_restart_clear 120
	check_ssh
}

check_ssh() {
	local attempts lan_ip username

	if [[ "$SSH_CHECK" != "true" ]]; then
		pass "SSH check skipped"
		return
	fi
	if ! command -v ssh >/dev/null 2>&1; then
		warn "ssh is not available; skipping SSH check"
		return
	fi
	if [[ ! -f "$SSH_KEY" ]]; then
		warn "SSH key $SSH_KEY is missing; skipping SSH check"
		return
	fi

	lan_ip="$(jsonpath '{.status.lanIP}')"
	username="$(jsonpath '{.spec.access.ssh.username}')"
	if [[ -z "$lan_ip" || -z "$username" ]]; then
		warn "ComputeInstance/${NAME} does not report lanIP or username; skipping SSH check"
		return
	fi

	attempts=$((SSH_TIMEOUT_SECONDS / 5))
	if ((attempts < 1)); then
		attempts=1
	fi

	for _ in $(seq 1 "$attempts"); do
		if ssh \
			-i "$SSH_KEY" \
			-o BatchMode=yes \
			-o ConnectTimeout=5 \
			-o IdentitiesOnly=yes \
			-o StrictHostKeyChecking=no \
			-o UserKnownHostsFile=/dev/null \
			"${username}@${lan_ip}" \
			true >/dev/null 2>&1; then
			pass "SSH verified for ${username}@${lan_ip}"
			return
		fi
		sleep 5
	done

	fail "SSH did not become ready for ${username}@${lan_ip}"
}

require_command kubectl
require_command jq

section "Preflight"
kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" >/dev/null
pass "ComputeInstance/${NAMESPACE}/${NAME} exists"

case "$ACTION" in
status)
	print_status
	;;
start)
	start_instance
	;;
stop)
	stop_instance
	;;
planned-restart)
	planned_restart
	;;
resize)
	resize_instance
	;;
*)
	fail "COMPUTEINSTANCE_LIFECYCLE_ACTION must be status, start, stop, planned-restart, or resize"
	;;
esac
