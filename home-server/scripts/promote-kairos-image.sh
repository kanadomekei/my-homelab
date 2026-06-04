#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

IMAGE_NAME="${IMAGE_NAME:-ubuntu}"
IMAGE_VERSION="${IMAGE_VERSION:-}"
IMAGE_CHANNEL="${IMAGE_CHANNEL:-stable}"
RETENTION_DAYS="${RETENTION_DAYS:-}"

kairos_validate_image_name "$IMAGE_NAME"
kairos_validate_image_version "$IMAGE_VERSION"
[[ "$IMAGE_CHANNEL" =~ ^(stable|candidate|experimental)$ ]] || kairos_fail "IMAGE_CHANNEL must be stable, candidate, or experimental"

if [[ -z "$RETENTION_DAYS" ]]; then
  case "$IMAGE_CHANNEL" in
    stable) RETENTION_DAYS=0 ;;
    candidate) RETENTION_DAYS=180 ;;
    experimental) RETENTION_DAYS=30 ;;
  esac
fi

[[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]] || kairos_fail "RETENTION_DAYS must be numeric"

catalog_file="$(kairos_catalog_file "$IMAGE_NAME" "$IMAGE_VERSION")"
[[ -f "$catalog_file" ]] || kairos_fail "catalog file not found: $catalog_file"

delete_after="$(kairos_retention_delete_after "$RETENTION_DAYS")"
export IMAGE_CHANNEL RETENTION_DAYS DELETE_AFTER="$delete_after"

perl -0pi -e '
  my $channel = $ENV{"IMAGE_CHANNEL"};
  my $days = $ENV{"RETENTION_DAYS"};
  my $delete_after = $ENV{"DELETE_AFTER"};
  s/(kanadome\.com\/channel:\s*)\S+/${1}${channel}/g;
  s/(kanadome\.com\/retention-days:\s*)"[0-9]+"/${1}"${days}"/g;
  s/(spec:\n(?:  .+\n)*?  channel:\s*)\S+/${1}${channel}/s;
  s/(  retention:\n    days:\s*)[0-9]+/${1}${days}/s;
  s/(  retention:\n    days:\s*[0-9]+\n    deleteAfter:\s*)\S+/${1}${delete_after}/s;
' "$catalog_file"

echo "Promoted Kairos image catalog:"
echo "  file: ${catalog_file}"
echo "  channel: ${IMAGE_CHANNEL}"
echo "  retention_days: ${RETENTION_DAYS}"
echo "  delete_after: ${delete_after}"
