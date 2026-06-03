#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "::error::$1"
  exit 1
}

IMAGE_NAME="${IMAGE_NAME:-hadron}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
CONTAINER_IMAGE="${CONTAINER_IMAGE:-}"
OBJECT_KEY="${OBJECT_KEY:-}"
OBJECT_URL="${OBJECT_URL:-}"
SHA256="${SHA256:-}"
SIZE_BYTES="${SIZE_BYTES:-}"
DISK_SIZE_MB="${DISK_SIZE_MB:-}"
DISK_STATE_SIZE_MB="${DISK_STATE_SIZE_MB:-}"
GARAGE_BUCKET="${GARAGE_BUCKET:-kairos-images}"
GARAGE_ENDPOINT_URL="${GARAGE_ENDPOINT_URL:-https://garage.kanadome.com}"

[[ "$IMAGE_NAME" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || fail "image_name must be a DNS label"
[[ "$IMAGE_VERSION" =~ ^[A-Za-z0-9._+-]+$ ]] || fail "image_version is required and must be version-like"
[[ -n "$CONTAINER_IMAGE" ]] || fail "container_image is required"
[[ -n "$OBJECT_KEY" ]] || fail "object_key is required"
[[ -n "$OBJECT_URL" ]] || fail "object_url is required"
[[ "$SHA256" =~ ^[a-f0-9]{64}$ ]] || fail "sha256 must be a hex sha256"
[[ "$SIZE_BYTES" =~ ^[0-9]+$ ]] || fail "size_bytes must be numeric"
[[ "$DISK_SIZE_MB" =~ ^[0-9]+$ ]] || fail "disk_size_mb must be numeric"
[[ "$DISK_STATE_SIZE_MB" =~ ^[0-9]+$ ]] || fail "disk_state_size_mb must be numeric"

safe_version="$(printf '%s' "$IMAGE_VERSION" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')"
catalog_file="home-server/images/kairos/catalog/${IMAGE_NAME}-${safe_version}.yaml"
mkdir -p "$(dirname "$catalog_file")"

cat >"$catalog_file" <<EOF
apiVersion: kanadome.com/v1alpha1
kind: KairosImageArtifact
metadata:
  name: ${IMAGE_NAME}-${safe_version}
spec:
  imageName: ${IMAGE_NAME}
  imageVersion: ${IMAGE_VERSION}
  containerImage: ${CONTAINER_IMAGE}
  garageEndpointURL: ${GARAGE_ENDPOINT_URL}
  bucket: ${GARAGE_BUCKET}
  objectKey: ${OBJECT_KEY}
  url: ${OBJECT_URL}
  sha256: ${SHA256}
  sizeBytes: ${SIZE_BYTES}
  diskSizeMB: ${DISK_SIZE_MB}
  diskStateSizeMB: ${DISK_STATE_SIZE_MB}
EOF

echo "Rendered $catalog_file"
