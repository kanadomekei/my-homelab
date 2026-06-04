#!/usr/bin/env bash

kairos_fail() {
  echo "::error::$1"
  exit 1
}

kairos_validate_image_name() {
  local value="$1"
  [[ "$value" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] || kairos_fail "image_name must be a DNS label"
}

kairos_validate_image_version() {
  local value="$1"
  [[ "$value" =~ ^[A-Za-z0-9._+-]+$ ]] || kairos_fail "image_version is required and must be version-like"
}

kairos_safe_version() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//'
}

kairos_qcow2_name() {
  printf '%s-%s.qcow2' "$1" "$2"
}

kairos_object_prefix() {
  printf 'kairos/%s/%s' "$1" "$2"
}

kairos_object_key() {
  local image_name="$1"
  local image_version="$2"
  printf '%s/%s' "$(kairos_object_prefix "$image_name" "$image_version")" "$(kairos_qcow2_name "$image_name" "$image_version")"
}

kairos_object_url() {
  local endpoint_url="$1"
  local bucket="$2"
  local object_key="$3"
  printf '%s/%s/%s' "${endpoint_url%/}" "$bucket" "$object_key"
}

kairos_internal_import_url() {
  local object_key="$1"
  local endpoint_url="${2:-http://garage.garage.svc.cozy.local:3900}"
  local bucket="${3:-kairos-images}"
  kairos_object_url "$endpoint_url" "$bucket" "$object_key"
}

kairos_catalog_file() {
  local image_name="$1"
  local image_version="$2"
  printf 'home-server/images/kairos/catalog/%s-%s.yaml' "$image_name" "$(kairos_safe_version "$image_version")"
}

kairos_catalog_value() {
  local file="$1"
  local key="$2"
  awk -v key="$key" '
    $1 == key ":" {
      $1 = ""
      sub(/^ +/, "")
      gsub(/^"|"$/, "")
      print
      exit
    }
  ' "$file"
}

kairos_retention_delete_after() {
  local retention_days="$1"
  [[ "$retention_days" =~ ^[0-9]+$ ]] || kairos_fail "retention_days must be numeric"
  if [[ "$retention_days" == "0" ]]; then
    printf 'never'
    return
  fi
  date -u -d "+${retention_days} days" +%F
}
