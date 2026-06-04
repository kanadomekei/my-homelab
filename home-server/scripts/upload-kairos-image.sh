#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
OUTPUT_DIR="${OUTPUT_DIR:-build/kairos/${IMAGE_NAME}/${IMAGE_VERSION}}"
GARAGE_ENDPOINT_URL="${GARAGE_ENDPOINT_URL:-https://garage.kanadome.com}"
GARAGE_PUBLIC_ENDPOINT_URL="${GARAGE_PUBLIC_ENDPOINT_URL:-$GARAGE_ENDPOINT_URL}"
GARAGE_REGION="${GARAGE_REGION:-garage}"
GARAGE_BUCKET="${GARAGE_BUCKET:-kairos-images}"
OBJECT_PREFIX="${OBJECT_PREFIX:-$(kairos_object_prefix "$IMAGE_NAME" "$IMAGE_VERSION")}"

kairos_validate_image_name "$IMAGE_NAME"
kairos_validate_image_version "$IMAGE_VERSION"
[[ -n "${AWS_ACCESS_KEY_ID:-}" ]] || kairos_fail "AWS_ACCESS_KEY_ID is required"
[[ -n "${AWS_SECRET_ACCESS_KEY:-}" ]] || kairos_fail "AWS_SECRET_ACCESS_KEY is required"
command -v aws >/dev/null || kairos_fail "aws CLI is required"

qcow2_name="$(kairos_qcow2_name "$IMAGE_NAME" "$IMAGE_VERSION")"
qcow2_path="${OUTPUT_DIR}/${qcow2_name}"
sha_path="${OUTPUT_DIR}/SHA256SUMS"

[[ -f "$qcow2_path" ]] || kairos_fail "qcow2 not found: $qcow2_path"
[[ -f "$sha_path" ]] || kairos_fail "SHA256SUMS not found: $sha_path"

aws_args=(--endpoint-url "$GARAGE_ENDPOINT_URL" --region "$GARAGE_REGION")

aws "${aws_args[@]}" s3 cp "$qcow2_path" "s3://${GARAGE_BUCKET}/${OBJECT_PREFIX}/${qcow2_name}"
aws "${aws_args[@]}" s3 cp "$sha_path" "s3://${GARAGE_BUCKET}/${OBJECT_PREFIX}/SHA256SUMS"

object_key="${OBJECT_PREFIX}/${qcow2_name}"
object_url="$(kairos_object_url "$GARAGE_PUBLIC_ENDPOINT_URL" "$GARAGE_BUCKET" "$object_key")"
sha256="$(cut -d' ' -f1 "$sha_path")"
size_bytes="$(stat -c '%s' "$qcow2_path")"

{
  echo "KAIROS_OBJECT_KEY=${object_key}"
  echo "KAIROS_OBJECT_URL=${object_url}"
  echo "KAIROS_SHA256=${sha256}"
  echo "KAIROS_SIZE_BYTES=${size_bytes}"
} >>"${GITHUB_OUTPUT:-/dev/null}"

cat <<EOF
Uploaded Kairos image:
  s3: s3://${GARAGE_BUCKET}/${object_key}
  url: ${object_url}
  sha256: ${sha256}
  size_bytes: ${size_bytes}
EOF
