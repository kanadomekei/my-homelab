#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NODES="${TALOS_NODES:-192.168.11.10,192.168.11.3,192.168.11.11}"

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		printf '[FAIL] %s is required\n' "$1" >&2
		exit 2
	fi
}

cd "$ROOT_DIR"

require_command talosctl
require_command yq

IFS=',' read -r -a nodes <<<"$NODES"

printf 'NODE\tCLUSTER_PROXY_DISABLED\n'
for node in "${nodes[@]}"; do
	disabled="$(
		talosctl --nodes "$node" get machineconfig -o yaml 2>/dev/null |
			yq -r 'select(.metadata.type == "MachineConfigs.config.talos.dev") | .spec' |
			yq -N -r 'select(has("cluster")) | .cluster.proxy.disabled // "false"'
	)"
	disabled="${disabled%%$'\n'*}"
	printf '%s\t%s\n' "$node" "${disabled:-unknown}"
done
