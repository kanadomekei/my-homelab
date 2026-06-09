#!/usr/bin/env bash
set -euo pipefail

WATCH_NAMESPACES="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_NAMESPACES:-vm-workloads}"
CONTROLLER_NAMESPACE="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_NAMESPACE:-computeinstance-automation}"
RUNNER_SERVICE_ACCOUNT="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_RUNNER_SERVICE_ACCOUNT:-computeinstance-backup}"
RUNNER_IMAGE="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_RUNNER_IMAGE:-alpine/k8s:1.34.1}"
RUNNER_SCRIPT="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_RUNNER_SCRIPT:-/opt/computeinstance-backup/computeinstance-backup-schedule-runner.sh}"
SYNC_SECONDS="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_SYNC_SECONDS:-30}"
TIME_ZONE="${COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_TIME_ZONE:-Asia/Tokyo}"
FINALIZER="platform.kanadome.com/computeinstance-backup-schedule"

section() {
	printf '\n== %s ==\n' "$1"
}

log() {
	printf '[INFO] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

schedule_jsonpath() {
	local namespace="$1"
	local name="$2"
	local path="$3"
	kubectl -n "$namespace" get "computeinstancebackupschedule/${name}" -o "jsonpath=${path}" 2>/dev/null || true
}

patch_schedule_status() {
	local namespace="$1"
	local name="$2"
	local payload="$3"

	kubectl -n "$namespace" patch "computeinstancebackupschedule/${name}" \
		--subresource=status \
		--type=merge \
		-p "$payload" >/dev/null
}

set_schedule_phase() {
	local namespace="$1"
	local name="$2"
	local phase="$3"
	local reason="${4:-}"
	local message="${5:-}"
	local status="False"

	if [[ "$phase" == "Ready" ]]; then
		status="True"
	fi

	patch_schedule_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "phase": "${phase}",
    "reason": "${reason:-${phase}}",
    "message": "${message:-${phase}}",
    "conditions": [
      {
        "type": "Ready",
        "status": "${status}",
        "reason": "${reason:-${phase}}",
        "message": "${message:-${phase}}",
        "lastTransitionTime": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      }
    ]
  }
}
EOF
	)"
}

fail_schedule() {
	local namespace="$1"
	local name="$2"
	local reason="$3"
	local message="$4"

	warn "${namespace}/${name}: ${reason}: ${message}"
	set_schedule_phase "$namespace" "$name" Failed "$reason" "$message"
}

ensure_schedule_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers

	finalizers="$(kubectl -n "$namespace" get "computeinstancebackupschedule/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	if [[ " ${finalizers} " == *" ${FINALIZER} "* ]]; then
		return 0
	fi

	kubectl -n "$namespace" patch "computeinstancebackupschedule/${name}" \
		--type=json \
		-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers\",\"value\":[\"${FINALIZER}\"]}]" >/dev/null 2>&1 ||
		kubectl -n "$namespace" patch "computeinstancebackupschedule/${name}" \
			--type=json \
			-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers/-\",\"value\":\"${FINALIZER}\"}]" >/dev/null
}

remove_schedule_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers index

	read -r -a finalizers <<<"$(kubectl -n "$namespace" get "computeinstancebackupschedule/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	for index in "${!finalizers[@]}"; do
		if [[ "${finalizers[$index]}" == "$FINALIZER" ]]; then
			kubectl -n "$namespace" patch "computeinstancebackupschedule/${name}" \
				--type=json \
				-p="[{\"op\":\"remove\",\"path\":\"/metadata/finalizers/${index}\"}]" >/dev/null 2>&1 || true
			return 0
		fi
	done
}

cronjob_name() {
	local namespace="$1"
	local name="$2"
	printf 'cibs-%s-%s' "$namespace" "$name" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-52 |
		sed -E 's/-+$//'
}

cron_for_schedule() {
	local schedule="$1"

	case "$schedule" in
	daily)
		printf '10 18 * * *'
		;;
	weekly)
		printf '10 19 * * 0'
		;;
	monthly)
		printf '10 20 1 * *'
		;;
	*)
		return 1
		;;
	esac
}

delete_schedule_cronjob() {
	local namespace="$1"
	local name="$2"
	local job

	job="$(schedule_jsonpath "$namespace" "$name" '{.status.cronJobName}')"
	if [[ -z "$job" ]]; then
		job="$(cronjob_name "$namespace" "$name")"
	fi

	kubectl -n "$CONTROLLER_NAMESPACE" delete "cronjob/${job}" \
		--ignore-not-found \
		--wait=false >/dev/null 2>&1 || true
}

apply_schedule_cronjob() {
	local namespace="$1"
	local name="$2"
	local target="$3"
	local schedule="$4"
	local mode="$5"
	local power_policy="$6"
	local retention="$7"
	local suspend="$8"
	local cron="$9"
	local job="${10}"

	kubectl -n "$CONTROLLER_NAMESPACE" apply -f - <<EOF
apiVersion: batch/v1
kind: CronJob
metadata:
  name: ${job}
  labels:
    app.kubernetes.io/name: computeinstance-backup-schedule
    app.kubernetes.io/part-of: computeinstance-backup-automation
    platform.kanadome.com/computeinstance-backup-schedule: ${name}
    platform.kanadome.com/computeinstance-backup-schedule-namespace: ${namespace}
    platform.kanadome.com/computeinstance: ${target}
spec:
  schedule: "${cron}"
  timeZone: ${TIME_ZONE}
  suspend: ${suspend}
  concurrencyPolicy: Forbid
  startingDeadlineSeconds: 900
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      backoffLimit: 0
      template:
        metadata:
          labels:
            app.kubernetes.io/name: computeinstance-backup-schedule
            app.kubernetes.io/part-of: computeinstance-backup-automation
            platform.kanadome.com/computeinstance-backup-schedule: ${name}
            platform.kanadome.com/computeinstance-backup-schedule-namespace: ${namespace}
            platform.kanadome.com/computeinstance: ${target}
        spec:
          serviceAccountName: ${RUNNER_SERVICE_ACCOUNT}
          automountServiceAccountToken: true
          restartPolicy: Never
          securityContext:
            runAsNonRoot: true
            runAsUser: 1001
            runAsGroup: 1001
            fsGroup: 1001
            seccompProfile:
              type: RuntimeDefault
          containers:
            - name: schedule
              image: ${RUNNER_IMAGE}
              imagePullPolicy: IfNotPresent
              command:
                - /bin/bash
                - ${RUNNER_SCRIPT}
              env:
                - name: HOME
                  value: /tmp
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_NAMESPACE
                  value: ${namespace}
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_NAME
                  value: ${name}
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_TARGET
                  value: ${target}
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE
                  value: ${mode}
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY
                  value: ${power_policy}
                - name: COMPUTEINSTANCE_BACKUP_SCHEDULE_RETENTION
                  value: ${retention}
              securityContext:
                allowPrivilegeEscalation: false
                readOnlyRootFilesystem: true
                capabilities:
                  drop:
                    - ALL
              volumeMounts:
                - name: scripts
                  mountPath: /opt/computeinstance-backup
                  readOnly: true
                - name: tmp
                  mountPath: /tmp
          volumes:
            - name: scripts
              configMap:
                name: computeinstance-backup-scripts
                defaultMode: 0555
            - name: tmp
              emptyDir: {}
EOF
}

reconcile_schedule() {
	local namespace="$1"
	local name="$2"
	local deletion_timestamp target schedule mode power_policy retention suspend cron job

	deletion_timestamp="$(kubectl -n "$namespace" get "computeinstancebackupschedule/${name}" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null || true)"
	if [[ -n "$deletion_timestamp" ]]; then
		delete_schedule_cronjob "$namespace" "$name"
		remove_schedule_finalizer "$namespace" "$name"
		return 0
	fi

	ensure_schedule_finalizer "$namespace" "$name"

	target="$(schedule_jsonpath "$namespace" "$name" '{.spec.targetRef.name}')"
	schedule="$(schedule_jsonpath "$namespace" "$name" '{.spec.schedule}')"
	mode="$(schedule_jsonpath "$namespace" "$name" '{.spec.mode}')"
	power_policy="$(schedule_jsonpath "$namespace" "$name" '{.spec.powerPolicy}')"
	retention="$(schedule_jsonpath "$namespace" "$name" '{.spec.retention}')"
	suspend="$(schedule_jsonpath "$namespace" "$name" '{.spec.suspend}')"
	if [[ -z "$mode" ]]; then
		mode="StoppedSnapshot"
	fi
	if [[ -z "$retention" ]]; then
		retention="168h"
	fi
	if [[ -z "$suspend" ]]; then
		suspend="false"
	fi

	if [[ -z "$target" ]]; then
		fail_schedule "$namespace" "$name" MissingTarget "spec.targetRef.name is required"
		return 0
	fi
	if ! cron="$(cron_for_schedule "$schedule")"; then
		fail_schedule "$namespace" "$name" InvalidSchedule "Unsupported schedule ${schedule:-missing}"
		return 0
	fi
	if [[ "$mode" != "StoppedSnapshot" && "$mode" != "OnlineSnapshot" ]]; then
		fail_schedule "$namespace" "$name" InvalidMode "Unsupported mode ${mode:-missing}"
		return 0
	fi
	if [[ "$power_policy" != "RequireStopped" && "$power_policy" != "AutoStopStart" && "$power_policy" != "SnapshotOnly" ]]; then
		fail_schedule "$namespace" "$name" InvalidPowerPolicy "Unsupported powerPolicy ${power_policy:-missing}"
		return 0
	fi
	if [[ "$mode" == "OnlineSnapshot" && "$power_policy" != "SnapshotOnly" ]]; then
		fail_schedule "$namespace" "$name" InvalidPowerPolicy "OnlineSnapshot requires powerPolicy SnapshotOnly"
		return 0
	fi
	if [[ "$mode" == "StoppedSnapshot" && "$power_policy" == "SnapshotOnly" ]]; then
		fail_schedule "$namespace" "$name" InvalidPowerPolicy "SnapshotOnly is only valid with OnlineSnapshot"
		return 0
	fi
	if ! kubectl -n "$namespace" get "computeinstance/${target}" >/dev/null 2>&1; then
		fail_schedule "$namespace" "$name" TargetNotFound "ComputeInstance/${target} was not found"
		return 0
	fi

	job="$(cronjob_name "$namespace" "$name")"
	apply_schedule_cronjob "$namespace" "$name" "$target" "$schedule" "$mode" "$power_policy" "$retention" "$suspend" "$cron" "$job"
	patch_schedule_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "phase": "Ready",
    "reason": "Ready",
    "message": "CronJob/${job} is reconciled",
    "cronJobName": "${job}",
    "cron": "${cron}",
    "timeZone": "${TIME_ZONE}",
    "conditions": [
      {
        "type": "Ready",
        "status": "True",
        "reason": "Ready",
        "message": "CronJob/${job} is reconciled",
        "lastTransitionTime": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      }
    ]
  }
}
EOF
	)"
}

sync_once() {
	local namespace names name

	for namespace in $WATCH_NAMESPACES; do
		names="$(kubectl -n "$namespace" get computeinstancebackupschedules.platform.kanadome.com \
			-o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)"
		while IFS= read -r name; do
			[[ -z "$name" ]] && continue
			reconcile_schedule "$namespace" "$name" || warn "${namespace}/${name}: reconcile failed"
		done <<<"$names"
	done
}

section "ComputeInstanceBackupSchedule controller"
log "watch namespaces: ${WATCH_NAMESPACES}"
while true; do
	sync_once
	sleep "$SYNC_SECONDS"
done
