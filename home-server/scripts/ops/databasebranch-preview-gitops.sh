#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
GENERATOR="${ROOT_DIR}/home-server/scripts/ops/databasebranch-preview-yaml.sh"

ACTION=""
NAMESPACE="database-branch-smoke"
SOURCE="app-main"
PR_NUMBER=""
BRANCH_NAME=""
APP_REPO="kanadomekei/my-cozystack"
DATABASE_NAME="app"
DATABASE_OWNER="app"
TTL="72h"
STORAGE_SIZE="1Gi"
STORAGE_CLASS="ceph-block"
PREVIEW_DIR="${ROOT_DIR}/home-server/gitops/workloads/databases/smoke/database-branch-smoke/preview"
ALLOWED_SOURCES="${DATABASEBRANCH_PREVIEW_ALLOWED_SOURCES:-app-main}"

usage() {
	cat <<EOF
Usage: $0 create|delete --pr NUMBER [options]

Manage GitOps preview DatabaseBranch manifests without writing to Kubernetes.

Actions:
  create            Generate or update the DatabaseBranch manifest.
  delete            Remove the DatabaseBranch manifest.

Options:
  --namespace       Target namespace. Default: database-branch-smoke.
  --source          Source DatabaseInstance. Default: app-main.
  --pr              Pull request number.
  --name            DatabaseBranch name. Default: <source>-pr-<pr>.
  --app-repo        Application repository in owner/name form. Default: kanadomekei/my-cozystack.
  --database        Branch database name. Default: app.
  --owner           Branch owner role. Default: app.
  --ttl             Branch lifetime. Default: 72h.
  --storage-size    Branch PVC size. Default: 1Gi.
  --storage-class   Branch StorageClass. Default: ceph-block.
  --preview-dir     Directory containing preview manifests and kustomization.yaml.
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

validate_app_repo() {
	local value="$1"
	[[ "$value" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
		fail "--app-repo must be in owner/name form: $value"
}

validate_allowed_source() {
	local source="$1"
	local allowed
	for allowed in $ALLOWED_SOURCES; do
		if [[ "$source" == "$allowed" ]]; then
			return 0
		fi
	done
	fail "--source is not allowed: ${source}; allowed: ${ALLOWED_SOURCES}"
}

write_kustomization() {
	local tmp
	tmp="$(mktemp)"

	mapfile -t resources < <(
		find "$PREVIEW_DIR" -maxdepth 1 -type f -name '*.yaml' ! -name 'kustomization.yaml' \
			-printf '%f\n' | sort
	)

	{
		printf 'apiVersion: kustomize.config.k8s.io/v1beta1\n'
		printf 'kind: Kustomization\n\n'
		if ((${#resources[@]} == 0)); then
			printf 'resources: []\n'
		else
			printf 'resources:\n'
			for resource in "${resources[@]}"; do
				printf '  - %s\n' "$resource"
			done
		fi
	} >"$tmp"

	mv "$tmp" "${PREVIEW_DIR}/kustomization.yaml"
}

if (($# == 0)); then
	usage >&2
	exit 1
fi

ACTION="$1"
case "$ACTION" in
create | delete)
	shift
	;;
-h | --help)
	usage
	exit 0
	;;
*)
	usage >&2
	fail "unknown action: $ACTION"
	;;
esac

while (($# > 0)); do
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
	--preview-dir)
		require_value "$1" "${2:-}"
		PREVIEW_DIR="$2"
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

[[ -n "$PR_NUMBER" ]] || fail "--pr is required"
[[ "$PR_NUMBER" =~ ^[1-9][0-9]*$ ]] || fail "--pr must be a positive integer"
validate_app_repo "$APP_REPO"
validate_allowed_source "$SOURCE"

if [[ -z "$BRANCH_NAME" ]]; then
	BRANCH_NAME="$(dns_label "${SOURCE}-pr-${PR_NUMBER}")"
fi

mkdir -p "$PREVIEW_DIR"
manifest_path="${PREVIEW_DIR}/${BRANCH_NAME}.yaml"

case "$ACTION" in
create)
	"$GENERATOR" \
		--namespace "$NAMESPACE" \
		--source "$SOURCE" \
		--pr "$PR_NUMBER" \
		--name "$BRANCH_NAME" \
		--app-repo "$APP_REPO" \
		--database "$DATABASE_NAME" \
		--owner "$DATABASE_OWNER" \
		--ttl "$TTL" \
		--storage-size "$STORAGE_SIZE" \
		--storage-class "$STORAGE_CLASS" \
		--output "$manifest_path" >/dev/null
	write_kustomization
	printf '[PASS] preview manifest ready: %s\n' "$manifest_path"
	;;
delete)
	rm -f "$manifest_path"
	write_kustomization
	printf '[PASS] preview manifest removed: %s\n' "$manifest_path"
	;;
esac
