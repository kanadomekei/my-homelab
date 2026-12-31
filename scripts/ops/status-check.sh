#!/usr/bin/env bash
# Look at the cluster from outside it. Prometheus alerts cover the details; this
# covers what alerts cannot: the alerts themselves, the PC, R2 and Cloudflare.
# usage: status-check.sh [daily|weekly]
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MODE="${1:-daily}"
export KUBECONFIG="${KUBECONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/kube/kubeconfig}"
export TALOSCONFIG="${TALOSCONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/talosconfig}"
export CLOUDFLARE_ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-cbe99eea7a3062601170e6b35dcb630d}"

failed=false
section() { printf '\n== %s ==\n' "$1"; }
pass() { printf '[PASS] %s\n' "$1"; }
warn() { printf '[WARN] %s\n' "$1" >&2; }
fail() {
	printf '[FAIL] %s\n' "$1" >&2
	failed=true
}

# expect_none DESCRIPTION COMMAND...: the command must succeed and print nothing.
expect_none() {
	local description="$1" output
	shift
	if ! output="$("$@" 2>&1)"; then
		fail "$description: check failed: $output"
	elif [[ -n "$output" ]]; then
		fail "$description: ${output//$'\n'/, }"
	else
		pass "$description: none"
	fi
}

not_ready_nodes() { # yes|no: is the node allowed to be switched off?
	kubectl get nodes -o json | jq -r --arg stoppable "$1" '.items[]
		| select((.metadata.labels["platform.kanadome.com/node-class"] == "stoppable") == ($stoppable == "yes"))
		| select(any(.status.conditions[]; .type == "Ready" and .status == "True") | not) | .metadata.name'
}

unhealthy_pods() {
	kubectl get pods -A -o json | jq -r '.items[]
		| select(.status.phase == "Pending" or .status.phase == "Failed" or .status.phase == "Unknown"
			or any(.status.containerStatuses[]?; .state.waiting.reason // "" | test("BackOff|Err")))
		| select(.status.reason != "Evicted")
		| "\(.metadata.namespace)/\(.metadata.name)"'
}

# Each of the three members must answer, follow the same leader and report no error.
bad_etcd() {
	local node row leader leaders=()
	for node in 192.168.11.10 192.168.11.3 192.168.11.11; do
		# Columns: node, member, size, unit, used, unit, percent, leader, ...
		if ! row="$(timeout 15 talosctl -e "$node" -n "$node" etcd status 2>/dev/null | awk 'NR == 2')" || [[ -z "$row" ]]; then
			echo "$node does not answer"
			continue
		fi
		leader="$(awk '{print $8}' <<<"$row")"
		[[ "$leader" =~ ^[0-9a-f]+$ && ! "$leader" =~ ^0+$ ]] || echo "$node has no leader"
		[[ "$(awk '{print $12}' <<<"$row")" == false ]] || echo "$node is not a full member"
		[[ -z "$(awk '{for (i = 15; i <= NF; i++) printf "%s ", $i}' <<<"$row")" ]] || echo "$node reports an error"
		leaders+=("$leader")
	done
	[[ "$(printf '%s\n' "${leaders[@]}" | sort -u | wc -l)" -le 1 ]] || echo "members disagree about the leader"
}

not_ready_flux() {
	kubectl get kustomizations.kustomize.toolkit.fluxcd.io,helmreleases -A -o json | jq -r '.items[]
		| select(.spec.suspend == true or any(.status.conditions[]?; .type == "Ready" and .status == "False"))
		| "\(.kind)/\(.metadata.name)"'
}

firing_alerts() {
	kubectl get --raw /api/v1/namespaces/monitoring/services/kube-prometheus-stack-prometheus:9090/proxy/api/v1/alerts |
		jq -r '.data.alerts[] | select(.state == "firing") | .labels
			| select(.alertname != "Watchdog" and .alertname != "InfoInhibitor") | "\(.alertname) \(.namespace // "")"'
}

bad_velero() {
	kubectl -n velero get backupstoragelocations,schedules -o json | jq -r '.items[]
		| select(.spec.paused == true or (.status.phase | IN("Available", "Enabled") | not)) | "\(.kind)/\(.metadata.name)"'
	kubectl -n velero get backups.velero.io -o json | jq -r '[.items[] | select(.metadata.labels["velero.io/schedule-name"])]
		| group_by(.metadata.labels["velero.io/schedule-name"])[] | max_by(.metadata.creationTimestamp)
		| select(.status.phase | IN("Completed", "InProgress", "New", "Finalizing", "WaitingForPluginOperations") | not)
		| "\(.metadata.name) \(.status.phase)"'
}

check_daily() {
	section "Kubernetes"
	expect_none "nodes not ready" not_ready_nodes no
	local stopped
	stopped="$(not_ready_nodes yes)"
	[[ -z "$stopped" ]] || warn "optional node is off: $stopped"
	expect_none "etcd problems" bad_etcd
	expect_none "unhealthy Pods" unhealthy_pods
	expect_none "Flux units suspended or not ready" not_ready_flux
	expect_none "firing alerts" firing_alerts

	section "Storage and secrets"
	local health pod sealed
	health="$(kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph health 2>/dev/null)"
	if [[ "$health" == HEALTH_OK* ]]; then pass "Ceph is healthy"; else fail "Ceph: ${health:-unreachable}"; fi
	for pod in vault-0 vault-1 vault-2; do
		# "vault status" exits 2 when sealed but still prints the state.
		sealed="$(kubectl -n vault exec "$pod" -- vault status -format=json 2>/dev/null | jq -r .sealed)"
		if [[ "$sealed" == false ]]; then pass "$pod is unsealed"; else fail "$pod is sealed or down"; fi
	done

	section "Backups"
	expect_none "failed or paused in Velero" bad_velero
	local name recent
	for name in etcd vault open-webui; do
		recent="$(find "$HOME/backups/$name" -maxdepth 1 -type f -name "${name}-*" ! -name '*.part' -mmin -2880 2>/dev/null | sort | tail -1)"
		if [[ -n "$recent" ]]; then pass "$name backup: $recent"; else fail "no $name backup on this PC in 48 hours"; fi
	done

	section "VM"
	if timeout 5 bash -c '</dev/tcp/192.168.11.240/22' 2>/dev/null; then
		pass "debian-12-lan accepts SSH"
	else
		fail "debian-12-lan does not accept SSH on 192.168.11.240"
	fi
}

check_r2_lifecycle() {
	local rules reaching
	if ! rules="$(cf r2 buckets lifecycle get home-lab-backup 2>&1)"; then
		fail "cannot read the R2 lifecycle rules: $rules"
		return
	fi
	# Kopia keeps old blobs that new backups still need. An age limit there
	# destroys every backup.
	reaching="$(jq -r '.rules[]? | select(.enabled != false and .deleteObjectsTransition != null)
		| (.conditions.prefix // "") as $prefix
		| select(("velero/plain-talos/kopia/" | startswith($prefix)) or ($prefix | startswith("velero/plain-talos/kopia/")))
		| .id' <<<"$rules")" || reaching="unreadable rules"
	if [[ -z "$reaching" ]]; then pass "no R2 expiry reaches kopia/"; else fail "R2 expiry reaches kopia/: $reaching"; fi
}

check_offsite() {
	local copies name since
	if ! copies="$("$ROOT_DIR/hosts/rtx4070/offsite-backup.sh" list 2>&1)"; then
		fail "cannot list the backup copies in R2: $copies"
		return
	fi
	since="$(date -u -d '48 hours ago' +%Y-%m-%dT%H:%M:%S)"
	for name in etcd vault open-webui; do
		if awk -v since="$since" -v path="pc-backups/$name/" '$1 > since && index($2, path) == 1 && $3 > 0 {found = 1} END {exit !found}' <<<"$copies"; then
			pass "$name copy in R2 is recent"
		else
			fail "no $name copy in R2 in 48 hours"
		fi
	done
}

check_weekly() {
	section "Public endpoints"
	local name code
	for name in kite hubble ceph flux prometheus grafana kubevirt-manager; do
		code="$(curl -sS --retry 3 --connect-timeout 8 -o /dev/null -w '%{http_code}' "https://$name.kanadome.com")"
		# 302 is the Cloudflare Access login. 200 would mean it is open to anyone.
		if [[ "$code" == 302 ]]; then pass "$name asks for a login"; else fail "$name returned $code, expected the login redirect"; fi
	done

	section "Cloudflare"
	check_r2_lifecycle
	check_offsite
	if python "$ROOT_DIR/scripts/ops/cloudflare-inventory.py"; then pass "tunnel routes are as expected"; else fail "tunnel routes differ"; fi

	section "Recovery"
	if python "$ROOT_DIR/scripts/ci/restore-drill-status.py"; then pass "restore drills are current"; else fail "a restore drill is overdue"; fi
	if python "$ROOT_DIR/scripts/ci/vault-material-status.py"; then pass "Vault recovery material is in order"; else fail "Vault recovery material"; fi
}

case "$MODE" in
daily) commands=(kubectl jq talosctl) ;;
weekly) commands=(kubectl jq talosctl curl python cf) ;;
*)
	sed -n '2,4s/^# //p' "$0" >&2
	exit 2
	;;
esac
for command in "${commands[@]}"; do
	command -v "$command" >/dev/null || { fail "$command is required; use nix develop" && exit 2; }
done

check_daily
[[ "$MODE" == daily ]] || check_weekly

[[ "$failed" == false ]] || exit 1
printf '\n[PASS] %s status check completed\n' "$MODE"
