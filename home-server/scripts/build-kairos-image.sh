#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
CONTAINER_IMAGE="${CONTAINER_IMAGE:-quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.2}"
CLOUD_CONFIG_PATH="${CLOUD_CONFIG_PATH:-home-server/images/kairos/cloud-config/base.yaml}"
DISK_SIZE_MB="${DISK_SIZE_MB:-8192}"
DISK_STATE_SIZE_MB="${DISK_STATE_SIZE_MB:-6000}"
OUTPUT_DIR="${OUTPUT_DIR:-build/kairos/${IMAGE_NAME}/${IMAGE_VERSION}}"
AURORABOOT_IMAGE="${AURORABOOT_IMAGE:-quay.io/kairos/auroraboot:latest}"

kairos_validate_image_name "$IMAGE_NAME"
kairos_validate_image_version "$IMAGE_VERSION"
[[ "$DISK_SIZE_MB" =~ ^[0-9]+$ ]] || kairos_fail "disk_size_mb must be numeric"
[[ "$DISK_STATE_SIZE_MB" =~ ^[0-9]+$ ]] || kairos_fail "disk_state_size_mb must be numeric"
[[ -f "$CLOUD_CONFIG_PATH" ]] || kairos_fail "cloud_config_path not found: $CLOUD_CONFIG_PATH"
command -v docker >/dev/null || kairos_fail "docker is required"
command -v qemu-img >/dev/null || kairos_fail "qemu-img is required"

mkdir -p "$OUTPUT_DIR"
cp "$CLOUD_CONFIG_PATH" "$OUTPUT_DIR/cloud-config.yaml"

abs_output_dir="$(cd "$OUTPUT_DIR" && pwd)"
qcow2_name="$(kairos_qcow2_name "$IMAGE_NAME" "$IMAGE_VERSION")"
qcow2_path="${abs_output_dir}/${qcow2_name}"

rm -f "$qcow2_path" "${abs_output_dir}/SHA256SUMS"

docker run --rm --privileged \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "${abs_output_dir}:/aurora" \
  "$AURORABOOT_IMAGE" \
  --debug \
  --set "disable_http_server=true" \
  --set "disable_netboot=true" \
  --set "disk.efi=true" \
  --set "disk.size=${DISK_SIZE_MB}" \
  --set "disk.state_size=${DISK_STATE_SIZE_MB}" \
  --set "container_image=${CONTAINER_IMAGE}" \
  --cloud-config /aurora/cloud-config.yaml \
  --set "state_dir=/aurora"

mapfile -t raw_images < <(find "$abs_output_dir" -type f -name '*.raw' | sort)
[[ "${#raw_images[@]}" -gt 0 ]] || kairos_fail "AuroraBoot did not produce a .raw image in $abs_output_dir"
raw_image="${raw_images[0]}"

qemu-img convert -O qcow2 "$raw_image" "$qcow2_path"
(
  cd "$abs_output_dir"
  sha256sum "$qcow2_name" > SHA256SUMS
)

size_bytes="$(stat -c '%s' "$qcow2_path")"
sha256="$(cut -d' ' -f1 "${abs_output_dir}/SHA256SUMS")"

{
  echo "KAIROS_QCOW2_PATH=${qcow2_path}"
  echo "KAIROS_QCOW2_NAME=${qcow2_name}"
  echo "KAIROS_SHA256=${sha256}"
  echo "KAIROS_SIZE_BYTES=${size_bytes}"
  echo "KAIROS_OUTPUT_DIR=${abs_output_dir}"
} >>"${GITHUB_OUTPUT:-/dev/null}"

cat <<EOF
Built Kairos image:
  qcow2: ${qcow2_path}
  sha256: ${sha256}
  size_bytes: ${size_bytes}
EOF
