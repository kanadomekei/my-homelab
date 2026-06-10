#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MIGRATION_DIR="${ATLAS_MIGRATION_DIR:-home-server/database/migrations/postgres}"
DEV_URL="${ATLAS_DEV_URL:-postgres://postgres:postgres@127.0.0.1:5432/postgres?sslmode=disable&search_path=public}"
LINT_LATEST="${ATLAS_LINT_LATEST:-1}"
LINT_RETRIES="${ATLAS_LINT_RETRIES:-5}"

usage() {
	cat <<EOF
Usage: $0

Environment:
  ATLAS_MIGRATION_DIR  Migration directory to validate.
                       Default: home-server/database/migrations/postgres
  ATLAS_DEV_URL        Disposable Atlas dev database URL.
                       Default: postgres://postgres:postgres@127.0.0.1:5432/postgres?sslmode=disable&search_path=public
  ATLAS_LINT_LATEST    Number of latest migrations to lint.
                       Default: 1
  ATLAS_LINT_RETRIES   Retry count for Atlas lint with disposable dev DB.
                       Default: 5
EOF
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		printf '[FAIL] %s is required\n' "$1" >&2
		exit 2
	fi
}

atlas_lint() {
	atlas migrate lint \
		--dir "file://${MIGRATION_DIR}" \
		--dev-url "$DEV_URL" \
		--latest "$LINT_LATEST"
}

case "${1:-}" in
"") ;;
-h | --help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac

cd "$ROOT_DIR"

require_command atlas

if [[ ! -d "$MIGRATION_DIR" ]]; then
	printf '[FAIL] Atlas migration directory does not exist: %s\n' "$MIGRATION_DIR" >&2
	exit 1
fi

if ! find "$MIGRATION_DIR" -maxdepth 1 -type f -name '*.sql' | grep -q .; then
	printf '[FAIL] Atlas migration directory contains no SQL migrations: %s\n' "$MIGRATION_DIR" >&2
	exit 1
fi

printf '== Atlas migration validation ==\n'
atlas migrate validate \
	--dir "file://${MIGRATION_DIR}"

printf '\n== Atlas migration lint ==\n'
for attempt in $(seq 1 "$LINT_RETRIES"); do
	if atlas_lint; then
		break
	fi
	if [[ "$attempt" == "$LINT_RETRIES" ]]; then
		exit 1
	fi
	printf '[WARN] Atlas lint failed, retrying (%s/%s)\n' "$attempt" "$LINT_RETRIES" >&2
	sleep "$attempt"
done

printf '\n[PASS] Atlas migration lint completed\n'
