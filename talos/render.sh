#!/usr/bin/env bash
# Build the machine config of every node from the files here and the cluster's
# secrets. The results contain private keys, so they are written outside Git.
# usage: render.sh [OUTPUT_DIR]
#        TALOS_SECRETS=FILE uses other secrets, for example from `talosctl gen secrets`
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
private="$here/../.local/plain-talos-rebuild"
secrets="${TALOS_SECRETS:-$private/secrets.yaml}"
out="${1:-$private/rendered}"
# shellcheck source=versions.env disable=SC1091
source "$here/versions.env"
[[ -s "$secrets" ]] || { echo "no secrets file: $secrets" >&2 && exit 1; }
umask 077
mkdir -p "$out"

for file in "$here"/nodes/*.yaml; do
	node="$(basename "$file" .yaml)"
	role=controlplane
	patches=(--config-patch "@$here/cluster.yaml" --config-patch "@$here/controlplane.yaml")
	if [[ "$node" == talos-hyperv-a6 ]]; then
		role=worker
		patches=(--config-patch "@$here/cluster.yaml")
	fi
	talosctl gen config home-cloud https://192.168.11.10:6443 \
		--with-secrets "$secrets" \
		--talos-version "$TALOS_DEFAULTS" \
		--kubernetes-version "$KUBERNETES_VERSION" \
		--install-image "$TALOS_INSTALLER:$TALOS_VERSION" \
		"${patches[@]}" --config-patch "@$file" \
		--with-docs=false --with-examples=false \
		--output-types "$role" --output "$out/$node.yaml" --force 2>/dev/null ||
		{ echo "[FAIL] $node cannot be generated" >&2 && exit 1; }
	talosctl validate --mode metal --strict --config "$out/$node.yaml" >/dev/null
	echo "[PASS] $node ($role)"
done
