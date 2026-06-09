#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CONTROLLER_DIR="${ROOT_DIR}/home-server/controllers/computeinstance-automation"
IMAGE_REPO="${COMPUTEINSTANCE_AUTOMATION_IMAGE_REPO:-ghcr.io/kanadomekei/my-cozystack/computeinstance-automation}"
IMAGE_TAG="${COMPUTEINSTANCE_AUTOMATION_IMAGE_TAG:-$(git -C "$ROOT_DIR" rev-parse --short HEAD)}"
PLATFORMS="${COMPUTEINSTANCE_AUTOMATION_IMAGE_PLATFORMS:-linux/amd64,linux/arm64}"
OUTPUT_FILE="${COMPUTEINSTANCE_AUTOMATION_IMAGE_OUTPUT:-${ROOT_DIR}/.local/images/computeinstance-automation-image.txt}"
ALLOW_DIRTY="${COMPUTEINSTANCE_AUTOMATION_IMAGE_ALLOW_DIRTY:-false}"

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required; run through nix develop -c"
	fi
}

require_command git
require_command ko
require_command crane

if [[ "$ALLOW_DIRTY" != "true" && -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
	fail "working tree is dirty; commit first or set COMPUTEINSTANCE_AUTOMATION_IMAGE_ALLOW_DIRTY=true"
fi

mkdir -p "$(dirname "$OUTPUT_FILE")"

printf '[INFO] publishing computeinstance automation controller image\n'
printf '[INFO] repo=%s tag=%s platforms=%s\n' "$IMAGE_REPO" "$IMAGE_TAG" "$PLATFORMS"

image_ref="$(
	cd "$CONTROLLER_DIR"
	KO_DOCKER_REPO="$IMAGE_REPO" ko build \
		--bare \
		--tags "$IMAGE_TAG" \
		--platform "$PLATFORMS" \
		./cmd/manager
)"

digest="$(crane digest "$image_ref")"
pinned_ref="${IMAGE_REPO}@${digest}"

{
	printf 'image=%s\n' "$pinned_ref"
	printf 'taggedImage=%s\n' "${IMAGE_REPO}:${IMAGE_TAG}"
	printf 'sourceRevision=%s\n' "$(git -C "$ROOT_DIR" rev-parse HEAD)"
	printf 'platforms=%s\n' "$PLATFORMS"
} >"$OUTPUT_FILE"

printf '[PASS] image=%s\n' "$pinned_ref"
printf '[PASS] wrote %s\n' "$OUTPUT_FILE"
