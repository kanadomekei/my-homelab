#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NAMESPACE="${NIXOS_COMPUTEINSTANCE_IMAGE_NAMESPACE:-vm-images}"
NAME="${NIXOS_COMPUTEINSTANCE_IMAGE_NAME:-nixos-26-05-cloudinit-amd64}"
SIZE="${NIXOS_COMPUTEINSTANCE_IMAGE_SIZE:-12Gi}"
CONFIG="${NIXOS_COMPUTEINSTANCE_IMAGE_CONFIG:-home-server/scripts/build/nixos-26-05-computeinstance.nix}"
OUT_LINK="${NIXOS_COMPUTEINSTANCE_IMAGE_OUT:-.local/vm-images/nixos-26-05-computeinstance}"
CATALOG_MANIFEST="${NIXOS_COMPUTEINSTANCE_IMAGE_CATALOG_MANIFEST:-home-server/gitops/platform/services/compute/vm-catalog/standard/nixos-26-05-cloudinit.yaml}"
WAIT_SECS="${NIXOS_COMPUTEINSTANCE_IMAGE_WAIT_SECS:-900}"
FORCE_UPLOAD="${NIXOS_COMPUTEINSTANCE_IMAGE_FORCE_UPLOAD:-false}"
NIXPKGS_REF="${NIXOS_COMPUTEINSTANCE_NIXPKGS_REF:-github:NixOS/nixpkgs/nixos-26.05}"
UPLOADPROXY_URL="${NIXOS_COMPUTEINSTANCE_UPLOADPROXY_URL:-}"
UPLOADPROXY_PORT="${NIXOS_COMPUTEINSTANCE_UPLOADPROXY_PORT:-18443}"
UPLOADPROXY_PORT_FORWARD_LOG="${NIXOS_COMPUTEINSTANCE_UPLOADPROXY_PORT_FORWARD_LOG:-/tmp/nixos-computeinstance-cdi-uploadproxy.log}"
port_forward_pid=""

section() {
	printf '\n== %s ==\n' "$1"
}

pass() {
	printf '[PASS] %s\n' "$1"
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

cleanup() {
	if [[ -n "$port_forward_pid" ]]; then
		kill "$port_forward_pid" >/dev/null 2>&1 || true
	fi
}

start_uploadproxy_port_forward() {
	if [[ -n "$UPLOADPROXY_URL" ]]; then
		return
	fi

	kubectl -n cdi get svc cdi-uploadproxy >/dev/null
	: >"$UPLOADPROXY_PORT_FORWARD_LOG"
	kubectl -n cdi port-forward --address 127.0.0.1 svc/cdi-uploadproxy "${UPLOADPROXY_PORT}:443" \
		>"$UPLOADPROXY_PORT_FORWARD_LOG" 2>&1 &
	port_forward_pid="$!"

	for _ in $(seq 1 30); do
		if grep -q "Forwarding from 127.0.0.1:${UPLOADPROXY_PORT}" "$UPLOADPROXY_PORT_FORWARD_LOG"; then
			UPLOADPROXY_URL="https://127.0.0.1:${UPLOADPROXY_PORT}"
			pass "using CDI uploadproxy port-forward $UPLOADPROXY_URL"
			return
		fi
		if ! kill -0 "$port_forward_pid" >/dev/null 2>&1; then
			cat "$UPLOADPROXY_PORT_FORWARD_LOG" >&2 || true
			fail "cdi-uploadproxy port-forward exited"
		fi
		sleep 1
	done

	cat "$UPLOADPROXY_PORT_FORWARD_LOG" >&2 || true
	fail "cdi-uploadproxy port-forward did not become ready"
}

find_image() {
	if [[ -f "$OUT_LINK" ]]; then
		case "$OUT_LINK" in
		*.qcow2 | *.qcow2.gz) printf '%s\n' "$OUT_LINK" && return 0 ;;
		esac
	fi

	find -L "$OUT_LINK" -type f \( -name '*.qcow2' -o -name '*.qcow2.gz' \) -print |
		sort |
		head -n 1
}

cd "$ROOT_DIR"
trap cleanup EXIT

require_command kubectl
require_command jq
require_command nix
require_command virtctl

section "Build NixOS KubeVirt image"
nixpkgs_path="$(
	nix flake metadata --json "$NIXPKGS_REF" |
		jq -r '.path'
)"
if [[ -z "$nixpkgs_path" || "$nixpkgs_path" == "null" ]]; then
	fail "failed to resolve nixpkgs path for $NIXPKGS_REF"
fi
pass "using nixpkgs source $NIXPKGS_REF at $nixpkgs_path"

nix run "${NIXPKGS_REF}#nixos-generators" -- \
	--format kubevirt \
	--configuration "$CONFIG" \
	--out-link "$OUT_LINK" \
	-I "nixpkgs=${nixpkgs_path}"

image_path="$(find_image)"
if [[ -z "$image_path" ]]; then
	find "$OUT_LINK" -maxdepth 3 -type f -print >&2
	fail "no qcow2 image found under $OUT_LINK"
fi
pass "built $image_path"

section "Ensure catalog upload DataVolume exists"
kubectl apply -f "$CATALOG_MANIFEST"
phase="$(kubectl -n "$NAMESPACE" get "datavolume/${NAME}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"

if [[ "$phase" == "Succeeded" && "$FORCE_UPLOAD" != "true" ]]; then
	pass "DataVolume/${NAME} is already Succeeded"
	exit 0
fi

kubectl -n "$NAMESPACE" wait "datavolume/${NAME}" \
	--for=jsonpath='{.status.phase}'=UploadReady \
	--timeout=5m >/dev/null || true
phase="$(kubectl -n "$NAMESPACE" get "datavolume/${NAME}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"

section "Upload NixOS image to CDI"
start_uploadproxy_port_forward
virtctl -n "$NAMESPACE" image-upload dv "$NAME" \
	--no-create \
	--image-path "$image_path" \
	--size "$SIZE" \
	--wait-secs "$WAIT_SECS" \
	--insecure \
	--uploadproxy-url "$UPLOADPROXY_URL"

kubectl -n "$NAMESPACE" wait "datavolume/${NAME}" \
	--for=jsonpath='{.status.phase}'=Succeeded \
	--timeout=30m
pass "DataVolume/${NAME} uploaded"
