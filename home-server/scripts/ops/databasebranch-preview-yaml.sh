#!/usr/bin/env bash
set -euo pipefail

NAMESPACE=""
SOURCE=""
PR_NUMBER=""
BRANCH_NAME=""
APP_REPO=""
DATABASE_NAME="app"
DATABASE_OWNER="app"
TTL="72h"
STORAGE_SIZE="1Gi"
STORAGE_CLASS="ceph-block"
OUTPUT=""

usage() {
	cat <<EOF
Usage: $0 --namespace NAMESPACE --source DATABASEINSTANCE --pr NUMBER [options]

Generate a schema-only DatabaseBranch manifest for PR preview environments.

Required:
  --namespace        Target namespace for the source DatabaseInstance and branch.
  --source           Source DatabaseInstance name.
  --pr               Pull request number.

Options:
  --name             DatabaseBranch name. Default: <source>-pr-<pr>.
  --app-repo         Application repository in owner/name form.
  --database         Branch database name. Default: app.
  --owner            Branch owner role. Default: app.
  --ttl              Branch lifetime. Default: 72h.
  --storage-size     Branch PVC size. Default: 1Gi.
  --storage-class    Branch StorageClass. Default: ceph-block.
  --output           Write YAML to this file instead of stdout.
EOF
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

require_value() {
	local flag="$1"
	local value="${2:-}"
	if [[ -z "$value" ]]; then
		fail "$flag requires a value"
	fi
}

dns_label() {
	printf '%s' "$1" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//; s/-+/-/g'
}

validate_name() {
	local label="$1"
	local value="$2"
	[[ "$value" =~ ^[a-z0-9]([-a-z0-9]*[a-z0-9])?$ ]] ||
		fail "$label must be a Kubernetes DNS label: $value"
}

validate_database_identifier() {
	local label="$1"
	local value="$2"
	[[ "$value" =~ ^[a-z][a-z0-9_]{0,62}$ ]] ||
		fail "$label must match ^[a-z][a-z0-9_]{0,62}$: $value"
}

validate_app_repo() {
	local value="$1"
	[[ "$value" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
		fail "--app-repo must be in owner/name form: $value"
}

while [[ "$#" -gt 0 ]]; do
	case "$1" in
	--namespace)
		require_value "$1" "${2:-}"
		NAMESPACE="$2"
		shift 2
		;;
	--source)
		require_value "$1" "${2:-}"
		SOURCE="$2"
		shift 2
		;;
	--pr)
		require_value "$1" "${2:-}"
		PR_NUMBER="$2"
		shift 2
		;;
	--name)
		require_value "$1" "${2:-}"
		BRANCH_NAME="$2"
		shift 2
		;;
	--app-repo)
		require_value "$1" "${2:-}"
		APP_REPO="$2"
		shift 2
		;;
	--database)
		require_value "$1" "${2:-}"
		DATABASE_NAME="$2"
		shift 2
		;;
	--owner)
		require_value "$1" "${2:-}"
		DATABASE_OWNER="$2"
		shift 2
		;;
	--ttl)
		require_value "$1" "${2:-}"
		TTL="$2"
		shift 2
		;;
	--storage-size)
		require_value "$1" "${2:-}"
		STORAGE_SIZE="$2"
		shift 2
		;;
	--storage-class)
		require_value "$1" "${2:-}"
		STORAGE_CLASS="$2"
		shift 2
		;;
	--output)
		require_value "$1" "${2:-}"
		OUTPUT="$2"
		shift 2
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		usage >&2
		fail "unknown argument: $1"
		;;
	esac
done

[[ -n "$NAMESPACE" ]] || fail "--namespace is required"
[[ -n "$SOURCE" ]] || fail "--source is required"
[[ -n "$PR_NUMBER" ]] || fail "--pr is required"
[[ -n "$APP_REPO" ]] || fail "--app-repo is required"
[[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ ]] || fail "--pr must be a positive integer"

if [[ -z "$BRANCH_NAME" ]]; then
	BRANCH_NAME="$(dns_label "${SOURCE}-pr-${PR_NUMBER}")"
fi

validate_name "namespace" "$NAMESPACE"
validate_name "source" "$SOURCE"
validate_name "name" "$BRANCH_NAME"
validate_app_repo "$APP_REPO"
validate_database_identifier "database" "$DATABASE_NAME"
validate_database_identifier "owner" "$DATABASE_OWNER"
[[ "$TTL" =~ ^([0-9]+h([0-9]+m)?([0-9]+s)?|[0-9]+m([0-9]+s)?)$ ]] ||
	fail "--ttl must be a Go-style duration using h/m/s: $TTL"
[[ "$STORAGE_SIZE" =~ ^([1-9][0-9]?|100)Gi$ ]] ||
	fail "--storage-size must be 1Gi through 100Gi: $STORAGE_SIZE"
[[ "$STORAGE_CLASS" == "ceph-block" ]] ||
	fail "--storage-class currently supports ceph-block only"

SECRET_NAME="${BRANCH_NAME}-pg-${DATABASE_OWNER}"

manifest="$(
	cat <<YAML
apiVersion: platform.kanadome.com/v1alpha1
kind: DatabaseBranch
metadata:
  name: ${BRANCH_NAME}
  namespace: ${NAMESPACE}
  labels:
    platform.kanadome.com/preview: "true"
    platform.kanadome.com/pr-number: "${PR_NUMBER}"
  annotations:
    platform.kanadome.com/app-repo: ${APP_REPO}
    platform.kanadome.com/source-databaseinstance: ${SOURCE}
    platform.kanadome.com/connection-secret: ${SECRET_NAME}
spec:
  sourceRef:
    name: ${SOURCE}
  mode: SchemaOnly
  ttl: ${TTL}
  storage:
    size: ${STORAGE_SIZE}
    storageClass: ${STORAGE_CLASS}
  database:
    name: ${DATABASE_NAME}
    owner: ${DATABASE_OWNER}
  monitoring:
    podMonitorEnabled: false
YAML
)"

if [[ -n "$OUTPUT" ]]; then
	mkdir -p "$(dirname "$OUTPUT")"
	printf '%s\n' "$manifest" >"$OUTPUT"
	printf '[PASS] wrote %s\n' "$OUTPUT" >&2
else
	printf '%s\n' "$manifest"
fi
