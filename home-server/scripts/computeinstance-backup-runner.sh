#!/usr/bin/env bash
set -euo pipefail

SCHEDULE="${COMPUTEINSTANCE_BACKUP_AUTOMATION_SCHEDULE:-daily}"
NAMESPACES="${COMPUTEINSTANCE_BACKUP_AUTOMATION_NAMESPACES:-vm-workloads}"
DRY_RUN="${COMPUTEINSTANCE_BACKUP_AUTOMATION_DRY_RUN:-false}"
HELPER="${COMPUTEINSTANCE_BACKUP_AUTOMATION_HELPER:-/opt/computeinstance-backup/computeinstance-backup.sh}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_BACKUP_AUTOMATION_WAIT_TIMEOUT:-30m}"
BACKUP_PREFIX="${COMPUTEINSTANCE_BACKUP_AUTOMATION_BACKUP_PREFIX:-auto-computeinstance}"

section() {
	printf '\n== %s ==\n' "$1"
}

pass() {
	printf '[PASS] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

backup_name() {
	local namespace="$1"
	local name="$2"
	local timestamp

	timestamp="$(date -u +%Y%m%d%H%M%S)"
	printf '%s-%s-%s-%s-%s\n' "$BACKUP_PREFIX" "$SCHEDULE" "$namespace" "$name" "$timestamp"
}

case "$SCHEDULE" in
daily | weekly | monthly) ;;
*) fail "COMPUTEINSTANCE_BACKUP_AUTOMATION_SCHEDULE must be daily, weekly, or monthly" ;;
esac
if [[ "$DRY_RUN" != "true" && "$DRY_RUN" != "false" ]]; then
	fail "COMPUTEINSTANCE_BACKUP_AUTOMATION_DRY_RUN must be true or false"
fi

require_command kubectl
require_command date

if [[ "$DRY_RUN" != "true" && ! -x "$HELPER" ]]; then
	fail "backup helper is not executable: $HELPER"
fi

section "Preflight"
kubectl -n velero get backupstoragelocation r2 >/dev/null
kubectl get volumesnapshotclass ceph-block >/dev/null
pass "Velero BackupStorageLocation and ceph-block VolumeSnapshotClass are available"

matches=0
failures=0

for namespace in $NAMESPACES; do
	section "Scan namespace/${namespace}"
	kubectl get namespace "$namespace" >/dev/null

	rows="$(
		kubectl -n "$namespace" get computeinstances.platform.kanadome.com \
			-o go-template='{{range .items}}{{printf "%s\t%v\t%s\t%s\n" .metadata.name .status.backupEnabled .status.backupSchedule .status.backupRetention}}{{end}}'
	)"
	if [[ -z "$rows" ]]; then
		pass "no ComputeInstances found in namespace/${namespace}"
		continue
	fi

	while IFS=$'\t' read -r name enabled instance_schedule retention; do
		[[ -n "$name" ]] || continue
		if [[ "$enabled" != "true" || "$instance_schedule" != "$SCHEDULE" ]]; then
			continue
		fi

		matches=$((matches + 1))
		backup="$(backup_name "$namespace" "$name")"
		printf 'selected namespace=%s computeinstance=%s schedule=%s retention=%s backup=%s\n' \
			"$namespace" "$name" "$instance_schedule" "${retention:-missing}" "$backup"

		if [[ "$DRY_RUN" == "true" ]]; then
			continue
		fi

		if ! COMPUTEINSTANCE_BACKUP_NAMESPACE="$namespace" \
			COMPUTEINSTANCE_BACKUP_NAME="$name" \
			COMPUTEINSTANCE_BACKUP_BACKUP_NAME="$backup" \
			COMPUTEINSTANCE_BACKUP_WAIT_TIMEOUT="$WAIT_TIMEOUT" \
			COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED=false \
			COMPUTEINSTANCE_BACKUP_RESTART_AFTER=true \
			"$HELPER"; then
			warn "backup failed for namespace=${namespace} computeinstance=${name}"
			failures=$((failures + 1))
		fi
	done <<<"$rows"
done

section "Result"
if [[ "$DRY_RUN" == "true" ]]; then
	pass "dry run selected $matches ComputeInstance(s) for schedule=$SCHEDULE"
elif [[ "$failures" -gt 0 ]]; then
	fail "$failures of $matches ComputeInstance backup(s) failed"
else
	pass "completed $matches ComputeInstance backup(s) for schedule=$SCHEDULE"
fi
