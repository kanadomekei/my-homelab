#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ACTION="${1:-check}"

NAMESPACE="${CILIUM_L2_CANARY_NAMESPACE:-vm-workloads}"
VM_NAME="${CILIUM_L2_CANARY_VM_NAME:-debian-12-demo}"
SERVICE_NAME="${CILIUM_L2_CANARY_SERVICE_NAME:-${VM_NAME}-ssh-lb}"
POOL_NAME="${CILIUM_L2_CANARY_POOL_NAME:-vm-canary-lan}"
POLICY_NAME="${CILIUM_L2_CANARY_POLICY_NAME:-vm-canary-lan}"
CANARY_IP="${CILIUM_L2_CANARY_IP:-}"
SSH_USER="${CILIUM_L2_CANARY_SSH_USER:-validator}"
SSH_IDENTITY="${CILIUM_L2_CANARY_SSH_IDENTITY:-}"

LABEL_KEY="exposure.kanadome.com/cilium-l2"
LABEL_VALUE="true"

section() {
	printf '\n== %s ==\n' "$1"
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

pass() {
	printf '[PASS] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

cilium_config_value() {
	kubectl -n kube-system get cm cilium-config -o "jsonpath={.data.$1}" 2>/dev/null || true
}

current_assigned_ip() {
	kubectl -n "$NAMESPACE" get "svc/$SERVICE_NAME" \
		-o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true
}

require_ipv4() {
	local ip="$1"

	if [[ ! "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
		fail "CILIUM_L2_CANARY_IP must be an IPv4 address"
	fi
}

require_canary_ip() {
	if [[ -z "$CANARY_IP" ]]; then
		fail "set CILIUM_L2_CANARY_IP to a reserved unused LAN address"
	fi
	require_ipv4 "$CANARY_IP"
}

check_not_node_ip() {
	local node_ips

	node_ips="$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.addresses[?(@.type=="InternalIP")].address}{"\n"}{end}')"
	if grep -Fxq "$CANARY_IP" <<<"$node_ips"; then
		fail "$CANARY_IP is a Kubernetes node InternalIP"
	fi
}

check_ping_conflict() {
	if ! command -v ping >/dev/null 2>&1; then
		warn "ping is unavailable; skipping best-effort LAN conflict probe"
		return 0
	fi

	if ping -c 1 -W 1 "$CANARY_IP" >/dev/null 2>&1; then
		fail "$CANARY_IP already responds to ping; choose a different reserved LAN IP"
	fi
}

print_cilium_state() {
	local kpr l2 lbipam routing
	local kube_proxy

	kpr="$(cilium_config_value kube-proxy-replacement)"
	l2="$(cilium_config_value enable-l2-announcements)"
	lbipam="$(cilium_config_value enable-lb-ipam)"
	routing="$(cilium_config_value routing-mode)"
	kube_proxy="$(kubectl -n kube-system get ds kube-proxy -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>/dev/null || true)"

	printf 'kube-proxy-replacement=%s\n' "${kpr:-<unset>}"
	printf 'enable-l2-announcements=%s\n' "${l2:-<unset>}"
	printf 'enable-lb-ipam=%s\n' "${lbipam:-<unset>}"
	printf 'routing-mode=%s\n' "${routing:-<unset>}"
	printf 'kube-proxy-daemonset=%s\n' "${kube_proxy:-absent}"
}

require_cilium_l2_ready() {
	local kpr l2 lbipam

	kpr="$(cilium_config_value kube-proxy-replacement)"
	l2="$(cilium_config_value enable-l2-announcements)"
	lbipam="$(cilium_config_value enable-lb-ipam)"

	[[ "$kpr" == "true" ]] || fail "Cilium kube-proxy replacement is not enabled"
	[[ "$l2" == "true" ]] || fail "Cilium L2 announcements are not enabled"
	[[ "$lbipam" == "true" ]] || fail "Cilium LB IPAM is not enabled"

	if kubectl -n kube-system get ds kube-proxy >/dev/null 2>&1; then
		fail "kube-proxy DaemonSet still exists; disable/remove it before the L2 canary"
	fi
}

require_talos_kube_proxy_disabled() {
	local mode_output bad_nodes

	require_command talosctl
	require_command yq

	mode_output="$(home-server/scripts/ops/talos-kube-proxy-mode.sh)"
	bad_nodes="$(awk 'NR > 1 && $2 != "true" {print $1"="$2}' <<<"$mode_output")"
	if [[ -n "$bad_nodes" ]]; then
		printf '%s\n' "$mode_output" >&2
		fail "Talos cluster.proxy.disabled is not true on every node: $bad_nodes"
	fi
}

require_vm_ready() {
	local phase ready

	kubectl -n "$NAMESPACE" get "vm/$VM_NAME" >/dev/null
	kubectl -n "$NAMESPACE" get "vmi/$VM_NAME" >/dev/null

	phase="$(kubectl -n "$NAMESPACE" get "vmi/$VM_NAME" -o jsonpath='{.status.phase}')"
	ready="$(kubectl -n "$NAMESPACE" get "vmi/$VM_NAME" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"

	[[ "$phase" == "Running" ]] || fail "vmi/$VM_NAME phase is $phase, expected Running"
	[[ "$ready" == "True" ]] || fail "vmi/$VM_NAME is not Ready"
}

render_resources() {
	cat <<EOF
apiVersion: cilium.io/v2
kind: CiliumLoadBalancerIPPool
metadata:
  name: ${POOL_NAME}
  labels:
    app.kubernetes.io/name: ${POOL_NAME}
    app.kubernetes.io/part-of: vm-exposure-canary
spec:
  disabled: false
  serviceSelector:
    matchLabels:
      ${LABEL_KEY}: "${LABEL_VALUE}"
  blocks:
    - start: ${CANARY_IP}
      stop: ${CANARY_IP}
---
apiVersion: cilium.io/v2alpha1
kind: CiliumL2AnnouncementPolicy
metadata:
  name: ${POLICY_NAME}
  labels:
    app.kubernetes.io/name: ${POLICY_NAME}
    app.kubernetes.io/part-of: vm-exposure-canary
spec:
  loadBalancerIPs: true
  externalIPs: false
  serviceSelector:
    matchLabels:
      ${LABEL_KEY}: "${LABEL_VALUE}"
  nodeSelector:
    matchExpressions:
      - key: kubernetes.io/os
        operator: In
        values:
          - linux
---
apiVersion: v1
kind: Service
metadata:
  name: ${SERVICE_NAME}
  namespace: ${NAMESPACE}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: standard-vm
    ${LABEL_KEY}: "${LABEL_VALUE}"
spec:
  type: LoadBalancer
  loadBalancerClass: io.cilium/l2-announcer
  externalTrafficPolicy: Cluster
  selector:
    kubevirt.io/domain: ${VM_NAME}
  ports:
    - name: ssh
      port: 22
      protocol: TCP
      targetPort: 22
EOF
}

wait_for_loadbalancer_ip() {
	local assigned

	for _ in $(seq 1 60); do
		assigned="$(current_assigned_ip)"
		if [[ -n "$assigned" ]]; then
			[[ "$assigned" == "$CANARY_IP" ]] || fail "assigned LoadBalancer IP is $assigned, expected $CANARY_IP"
			pass "LoadBalancer IP assigned: $assigned"
			return 0
		fi
		sleep 2
	done

	kubectl -n "$NAMESPACE" describe "svc/$SERVICE_NAME" >&2 || true
	fail "LoadBalancer IP was not assigned"
}

action_check() {
	section "Cilium state"
	print_cilium_state

	section "Canary resources"
	kubectl get "ciliumloadbalancerippool/$POOL_NAME" "ciliuml2announcementpolicy/$POLICY_NAME" \
		--ignore-not-found
	kubectl -n "$NAMESPACE" get "svc/$SERVICE_NAME" --ignore-not-found
}

action_preflight() {
	require_canary_ip

	section "Preflight"
	print_cilium_state
	require_cilium_l2_ready
	require_talos_kube_proxy_disabled
	check_not_node_ip
	check_ping_conflict
	pass "preflight checks passed"
}

action_apply() {
	action_preflight

	section "VM"
	require_vm_ready
	pass "vm/$VM_NAME is ready"

	section "Apply canary resources"
	render_resources | kubectl apply -f -
	wait_for_loadbalancer_ip

	section "Status"
	kubectl get "ciliumloadbalancerippool/$POOL_NAME" "ciliuml2announcementpolicy/$POLICY_NAME"
	kubectl -n "$NAMESPACE" get "svc/$SERVICE_NAME" -o wide
	kubectl -n kube-system get lease | grep "cilium-l2announce-${NAMESPACE}-${SERVICE_NAME}" || true
}

action_delete() {
	section "Delete canary resources"
	kubectl -n "$NAMESPACE" delete "svc/$SERVICE_NAME" --ignore-not-found
	kubectl delete "ciliuml2announcementpolicy/$POLICY_NAME" --ignore-not-found
	kubectl delete "ciliumloadbalancerippool/$POOL_NAME" --ignore-not-found
}

action_ssh() {
	local assigned identity

	assigned="${CANARY_IP:-$(current_assigned_ip)}"
	[[ -n "$assigned" ]] || fail "no canary IP is set or assigned"

	identity="$SSH_IDENTITY"
	if [[ -z "$identity" && -f "$HOME/.ssh/id_ed25519" ]]; then
		identity="$HOME/.ssh/id_ed25519"
	fi
	[[ -n "$identity" ]] || fail "set CILIUM_L2_CANARY_SSH_IDENTITY"

	ssh \
		-i "$identity" \
		-o BatchMode=yes \
		-o ConnectTimeout=5 \
		-o IdentitiesOnly=yes \
		-o StrictHostKeyChecking=no \
		-o UserKnownHostsFile=/dev/null \
		"${SSH_USER}@${assigned}" \
		'test -f /etc/debian_version'
	pass "SSH reached $SSH_USER@$assigned"
}

main() {
	cd "$ROOT_DIR"

	require_command kubectl

	case "$ACTION" in
	check)
		action_check
		;;
	preflight)
		action_preflight
		;;
	apply)
		action_apply
		;;
	delete)
		action_delete
		;;
	ssh)
		require_command ssh
		action_ssh
		;;
	*)
		printf 'usage: %s [check|preflight|apply|delete|ssh]\n' "$0" >&2
		exit 2
		;;
	esac
}

main "$@"
