#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${COMPUTEINSTANCE_BACKUP_SCHEDULE_NAMESPACE:-vm-workloads}"
SCHEDULE_NAME="${COMPUTEINSTANCE_BACKUP_SCHEDULE_NAME:-}"
TARGET_NAME="${COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET:-}"
MODE="${COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE:-StoppedSnapshot}"
POWER_POLICY="${COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY:-RequireStopped}"
RETENTION="${COMPUTEINSTANCE_BACKUP_SCHEDULE_RETENTION:-168h}"

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

backup_request_name() {
	local base timestamp
	timestamp="$(date -u +%Y%m%d%H%M%S)"
	base="$(printf 'cib-%s-%s' "$SCHEDULE_NAME" "$TARGET_NAME" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-47 |
		sed -E 's/-+$//')"
	printf '%s-%s' "$base" "$timestamp"
}

if [[ -z "$SCHEDULE_NAME" ]]; then
	fail "COMPUTEINSTANCE_BACKUP_SCHEDULE_NAME is required"
fi
if [[ -z "$TARGET_NAME" ]]; then
	fail "COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET is required"
fi
if [[ "$MODE" != "StoppedSnapshot" && "$MODE" != "OnlineSnapshot" ]]; then
	fail "unsupported backup mode: ${MODE}"
fi
if [[ "$POWER_POLICY" != "RequireStopped" && "$POWER_POLICY" != "AutoStopStart" ]]; then
	if [[ "$POWER_POLICY" != "SnapshotOnly" ]]; then
		fail "unsupported power policy: ${POWER_POLICY}"
	fi
fi
if [[ "$MODE" == "OnlineSnapshot" && "$POWER_POLICY" != "SnapshotOnly" ]]; then
	fail "OnlineSnapshot requires SnapshotOnly"
fi
if [[ "$MODE" == "StoppedSnapshot" && "$POWER_POLICY" == "SnapshotOnly" ]]; then
	fail "SnapshotOnly requires OnlineSnapshot"
fi

kubectl -n "$NAMESPACE" get "computeinstance/${TARGET_NAME}" >/dev/null

backup_name="$(backup_request_name)"
kubectl -n "$NAMESPACE" apply -f - <<EOF
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstanceBackup
metadata:
  name: ${backup_name}
  namespace: ${NAMESPACE}
  labels:
    app.kubernetes.io/name: computeinstance-backup
    app.kubernetes.io/part-of: computeinstance-backup-schedule
    platform.kanadome.com/computeinstance-backup-schedule: ${SCHEDULE_NAME}
    platform.kanadome.com/computeinstance: ${TARGET_NAME}
spec:
  targetRef:
    name: ${TARGET_NAME}
  mode: ${MODE}
  powerPolicy: ${POWER_POLICY}
  retention: ${RETENTION}
EOF

printf 'computeinstancebackup=%s\nnamespace=%s\ntarget=%s\nmode=%s\npowerPolicy=%s\nretention=%s\n' \
	"$backup_name" "$NAMESPACE" "$TARGET_NAME" "$MODE" "$POWER_POLICY" "$RETENTION"
