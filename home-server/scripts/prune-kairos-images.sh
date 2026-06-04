#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=home-server/scripts/lib/kairos-image.sh
source "${SCRIPT_DIR}/lib/kairos-image.sh"

CATALOG_DIR="${CATALOG_DIR:-home-server/images/kairos/catalog}"
TODAY="${TODAY:-$(date -u +%F)}"
DRY_RUN="${DRY_RUN:-true}"
GARAGE_REGION="${GARAGE_REGION:-garage}"
PRUNE_CATALOG_FILES="${PRUNE_CATALOG_FILES:-false}"

[[ "$DRY_RUN" == "true" || "$DRY_RUN" == "false" ]] || kairos_fail "DRY_RUN must be true or false"
[[ "$PRUNE_CATALOG_FILES" == "true" || "$PRUNE_CATALOG_FILES" == "false" ]] || kairos_fail "PRUNE_CATALOG_FILES must be true or false"
[[ -d "$CATALOG_DIR" ]] || kairos_fail "catalog directory not found: $CATALOG_DIR"

if [[ "$DRY_RUN" == "false" ]]; then
  command -v aws >/dev/null || kairos_fail "aws CLI is required when DRY_RUN=false"
  [[ -n "${AWS_ACCESS_KEY_ID:-}" ]] || kairos_fail "AWS_ACCESS_KEY_ID is required when DRY_RUN=false"
  [[ -n "${AWS_SECRET_ACCESS_KEY:-}" ]] || kairos_fail "AWS_SECRET_ACCESS_KEY is required when DRY_RUN=false"
fi

expired_count=0

while IFS= read -r -d '' file; do
  image_name="$(kairos_catalog_value "$file" imageName)"
  image_version="$(kairos_catalog_value "$file" imageVersion)"
  endpoint_url="$(kairos_catalog_value "$file" garageEndpointURL)"
  bucket="$(kairos_catalog_value "$file" bucket)"
  object_key="$(kairos_catalog_value "$file" objectKey)"
  delete_after="$(kairos_catalog_value "$file" deleteAfter)"

  [[ -n "$delete_after" ]] || continue
  [[ "$delete_after" != "never" ]] || continue

  if [[ "$delete_after" > "$TODAY" ]]; then
    continue
  fi

  expired_count=$((expired_count + 1))
  object_prefix="${object_key%/*}"

  cat <<EOF
Expired Kairos image:
  catalog: ${file}
  image: ${image_name} ${image_version}
  delete_after: ${delete_after}
  object: s3://${bucket}/${object_key}
  checksum: s3://${bucket}/${object_prefix}/SHA256SUMS
EOF

  if [[ "$DRY_RUN" == "false" ]]; then
    aws --endpoint-url "$endpoint_url" --region "$GARAGE_REGION" s3 rm "s3://${bucket}/${object_key}"
    aws --endpoint-url "$endpoint_url" --region "$GARAGE_REGION" s3 rm "s3://${bucket}/${object_prefix}/SHA256SUMS"
    if [[ "$PRUNE_CATALOG_FILES" == "true" ]]; then
      rm -f "$file"
      echo "  catalog_removed: ${file}"
    fi
  fi
done < <(find "$CATALOG_DIR" -maxdepth 1 -type f -name '*.yaml' -print0 | sort -z)

if [[ "$expired_count" -eq 0 ]]; then
  echo "No expired Kairos images found for ${TODAY}."
fi

echo "Expired Kairos image count: ${expired_count}"
