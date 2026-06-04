#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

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
GARAGE_INTERNAL_IMPORT_ENDPOINT_URL="${GARAGE_INTERNAL_IMPORT_ENDPOINT_URL:-http://garage.garage.svc.cozy.local:3900}"
IMAGE_CHANNEL="${IMAGE_CHANNEL:-candidate}"
RETENTION_DAYS="${RETENTION_DAYS:-180}"
SOURCE_REVISION="${SOURCE_REVISION:-unknown}"
GITHUB_RUN_ID="${GITHUB_RUN_ID:-unknown}"
BUILT_AT="${BUILT_AT:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"

kairos_validate_image_name "$IMAGE_NAME"
kairos_validate_image_version "$IMAGE_VERSION"
[[ -n "$CONTAINER_IMAGE" ]] || kairos_fail "container_image is required"
[[ -n "$OBJECT_KEY" ]] || kairos_fail "object_key is required"
[[ -n "$OBJECT_URL" ]] || kairos_fail "object_url is required"
[[ "$SHA256" =~ ^[a-f0-9]{64}$ ]] || kairos_fail "sha256 must be a hex sha256"
[[ "$SIZE_BYTES" =~ ^[0-9]+$ ]] || kairos_fail "size_bytes must be numeric"
[[ "$DISK_SIZE_MB" =~ ^[0-9]+$ ]] || kairos_fail "disk_size_mb must be numeric"
[[ "$DISK_STATE_SIZE_MB" =~ ^[0-9]+$ ]] || kairos_fail "disk_state_size_mb must be numeric"
[[ "$IMAGE_CHANNEL" =~ ^(stable|candidate|experimental)$ ]] || kairos_fail "image_channel must be stable, candidate, or experimental"
[[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]] || kairos_fail "retention_days must be numeric"

delete_after="$(kairos_retention_delete_after "$RETENTION_DAYS")"
internal_import_url="$(kairos_internal_import_url "$OBJECT_KEY" "$GARAGE_INTERNAL_IMPORT_ENDPOINT_URL" "$GARAGE_BUCKET")"
catalog_file="$(kairos_catalog_file "$IMAGE_NAME" "$IMAGE_VERSION")"
mkdir -p "$(dirname "$catalog_file")"

cat >"$catalog_file" <<EOF
apiVersion: kanadome.com/v1alpha1
kind: KairosImageArtifact
metadata:
  name: ${IMAGE_NAME}-$(kairos_safe_version "$IMAGE_VERSION")
  labels:
    kanadome.com/image-name: ${IMAGE_NAME}
    kanadome.com/channel: ${IMAGE_CHANNEL}
    kanadome.com/retention-days: "${RETENTION_DAYS}"
spec:
  imageName: ${IMAGE_NAME}
  imageVersion: ${IMAGE_VERSION}
  channel: ${IMAGE_CHANNEL}
  containerImage: ${CONTAINER_IMAGE}
  garageEndpointURL: ${GARAGE_ENDPOINT_URL}
  bucket: ${GARAGE_BUCKET}
  objectKey: ${OBJECT_KEY}
  url: ${OBJECT_URL}
  internalImportURL: ${internal_import_url}
  sha256: ${SHA256}
  sizeBytes: ${SIZE_BYTES}
  diskSizeMB: ${DISK_SIZE_MB}
  diskStateSizeMB: ${DISK_STATE_SIZE_MB}
  builtAt: ${BUILT_AT}
  sourceRevision: ${SOURCE_REVISION}
  githubRunID: "${GITHUB_RUN_ID}"
  retention:
    days: ${RETENTION_DAYS}
    deleteAfter: ${delete_after}
EOF

echo "Rendered $catalog_file"
