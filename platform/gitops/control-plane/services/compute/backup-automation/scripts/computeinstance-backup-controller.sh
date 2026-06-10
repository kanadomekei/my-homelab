#!/usr/bin/env bash
set -euo pipefail

WATCH_NAMESPACES="${COMPUTEINSTANCE_BACKUP_CONTROLLER_NAMESPACES:-vm-workloads}"
CONTROLLER_NAMESPACE="${COMPUTEINSTANCE_BACKUP_CONTROLLER_NAMESPACE:-computeinstance-automation}"
RUNNER_SERVICE_ACCOUNT="${COMPUTEINSTANCE_BACKUP_CONTROLLER_RUNNER_SERVICE_ACCOUNT:-computeinstance-backup}"
RUNNER_IMAGE="${COMPUTEINSTANCE_BACKUP_CONTROLLER_RUNNER_IMAGE:-alpine/k8s:1.34.1}"
RUNNER_SCRIPT="${COMPUTEINSTANCE_BACKUP_CONTROLLER_RUNNER_SCRIPT:-/opt/computeinstance-backup/computeinstance-backup.sh}"
SYNC_SECONDS="${COMPUTEINSTANCE_BACKUP_CONTROLLER_SYNC_SECONDS:-30}"
FINALIZER="platform.kanadome.com/computeinstance-backup"

section() {
	printf '\n== %s ==\n' "$1"
}

log() {
	printf '[INFO] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

jsonpath() {
	local namespace="$1"
	local name="$2"
	local path="$3"
	kubectl -n "$namespace" get "computeinstancebackup/${name}" -o "jsonpath=${path}" 2>/dev/null || true
}

patch_status() {
	local namespace="$1"
	local name="$2"
	local payload="$3"

	kubectl -n "$namespace" patch "computeinstancebackup/${name}" \
		--subresource=status \
		--type=merge \
		-p "$payload" >/dev/null
}

set_phase() {
	local namespace="$1"
	local name="$2"
	local phase="$3"
	local reason="${4:-}"
	local message="${5:-}"
	local status="False"

	if [[ "$phase" == "Completed" ]]; then
		status="True"
	fi

	patch_status "$namespace" "$name" "$(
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

fail_backup() {
	local namespace="$1"
	local name="$2"
	local reason="$3"
	local message="$4"

	warn "${namespace}/${name}: ${reason}: ${message}"
	set_phase "$namespace" "$name" Failed "$reason" "$message"
}

ensure_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers

	finalizers="$(kubectl -n "$namespace" get "computeinstancebackup/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	if [[ " ${finalizers} " == *" ${FINALIZER} "* ]]; then
		return 0
	fi

	kubectl -n "$namespace" patch "computeinstancebackup/${name}" \
		--type=json \
		-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers\",\"value\":[\"${FINALIZER}\"]}]" >/dev/null 2>&1 ||
		kubectl -n "$namespace" patch "computeinstancebackup/${name}" \
			--type=json \
			-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers/-\",\"value\":\"${FINALIZER}\"}]" >/dev/null
}

remove_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers index

	read -r -a finalizers <<<"$(kubectl -n "$namespace" get "computeinstancebackup/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	for index in "${!finalizers[@]}"; do
		if [[ "${finalizers[$index]}" == "$FINALIZER" ]]; then
			kubectl -n "$namespace" patch "computeinstancebackup/${name}" \
				--type=json \
				-p="[{\"op\":\"remove\",\"path\":\"/metadata/finalizers/${index}\"}]" >/dev/null 2>&1 || true
			return 0
		fi
	done
}

cleanup_runner_job() {
	local namespace="$1"
	local name="$2"
	local job

	job="$(jsonpath "$namespace" "$name" '{.status.runnerJobName}')"
	if [[ -z "$job" ]]; then
		job="$(runner_job_name "$namespace" "$name")"
	fi

	kubectl -n "$CONTROLLER_NAMESPACE" delete "job/${job}" \
		--ignore-not-found \
		--wait=false >/dev/null 2>&1 || true
}

backup_name() {
	local namespace="$1"
	local name="$2"
	printf 'computeinstancebackup-%s-%s' "$namespace" "$name" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-63 |
		sed -E 's/-+$//'
}

runner_job_name() {
	local namespace="$1"
	local name="$2"
	printf 'cib-%s-%s' "$namespace" "$name" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-63 |
		sed -E 's/-+$//'
}

create_runner_job() {
	local namespace="$1"
	local name="$2"
	local target="$3"
	local velero_backup="$4"
	local job="$5"
	local retention="$6"
	local require_stopped="$7"
	local restart_after="$8"
	local backup_mode="$9"

	kubectl -n "$CONTROLLER_NAMESPACE" apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${job}
  labels:
    app.kubernetes.io/name: computeinstance-backup
    app.kubernetes.io/part-of: computeinstance-backup-automation
    platform.kanadome.com/computeinstance-backup: ${name}
    platform.kanadome.com/computeinstance-backup-namespace: ${namespace}
spec:
  backoffLimit: 0
  template:
    metadata:
      labels:
        app.kubernetes.io/name: computeinstance-backup
        app.kubernetes.io/part-of: computeinstance-backup-automation
        platform.kanadome.com/computeinstance-backup: ${name}
        platform.kanadome.com/computeinstance-backup-namespace: ${namespace}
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
        - name: backup
          image: ${RUNNER_IMAGE}
          imagePullPolicy: IfNotPresent
          command:
            - /bin/bash
            - ${RUNNER_SCRIPT}
          env:
            - name: HOME
              value: /tmp
            - name: COMPUTEINSTANCE_BACKUP_NAMESPACE
              value: ${namespace}
            - name: COMPUTEINSTANCE_BACKUP_NAME
              value: ${target}
            - name: COMPUTEINSTANCE_BACKUP_BACKUP_NAME
              value: ${velero_backup}
            - name: COMPUTEINSTANCE_BACKUP_RETENTION
              value: ${retention}
            - name: COMPUTEINSTANCE_BACKUP_MODE
              value: ${backup_mode}
            - name: COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED
              value: "true"
            - name: COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED
              value: "${require_stopped}"
            - name: COMPUTEINSTANCE_BACKUP_RESTART_AFTER
              value: "${restart_after}"
            - name: COMPUTEINSTANCE_BACKUP_SNAPSHOT_HELPER_POD
              value: ${job}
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

reconcile_backup() {
	local namespace="$1"
	local name="$2"
	local deletion_timestamp phase mode power_policy target retention require_stopped restart_after root_pvc target_uid source_image source_size source_username source_ssh_secret job velero_backup started_at vmi_phase pvc_phase job_succeeded job_failed velero_phase csi_completed

	deletion_timestamp="$(kubectl -n "$namespace" get "computeinstancebackup/${name}" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null || true)"
	if [[ -n "$deletion_timestamp" ]]; then
		cleanup_runner_job "$namespace" "$name"
		remove_finalizer "$namespace" "$name"
		return 0
	fi

	ensure_finalizer "$namespace" "$name"

	phase="$(jsonpath "$namespace" "$name" '{.status.phase}')"
	if [[ "$phase" == "Completed" || "$phase" == "Failed" ]]; then
		return 0
	fi

	mode="$(jsonpath "$namespace" "$name" '{.spec.mode}')"
	power_policy="$(jsonpath "$namespace" "$name" '{.spec.powerPolicy}')"
	target="$(jsonpath "$namespace" "$name" '{.spec.targetRef.name}')"
	retention="$(jsonpath "$namespace" "$name" '{.spec.retention}')"
	if [[ -z "$retention" ]]; then
		retention="168h"
	fi

	if [[ "$mode" != "StoppedSnapshot" && "$mode" != "OnlineSnapshot" ]]; then
		fail_backup "$namespace" "$name" InvalidMode "Unsupported mode ${mode:-missing}"
		return 0
	fi
	if [[ "$power_policy" != "RequireStopped" && "$power_policy" != "AutoStopStart" && "$power_policy" != "SnapshotOnly" ]]; then
		fail_backup "$namespace" "$name" InvalidPowerPolicy "Unsupported powerPolicy ${power_policy:-missing}"
		return 0
	fi
	if [[ "$mode" == "OnlineSnapshot" && "$power_policy" != "SnapshotOnly" ]]; then
		fail_backup "$namespace" "$name" InvalidPowerPolicy "OnlineSnapshot requires powerPolicy SnapshotOnly"
		return 0
	fi
	if [[ "$mode" == "StoppedSnapshot" && "$power_policy" == "SnapshotOnly" ]]; then
		fail_backup "$namespace" "$name" InvalidPowerPolicy "SnapshotOnly is only valid with OnlineSnapshot"
		return 0
	fi
	require_stopped="true"
	restart_after="false"
	if [[ "$power_policy" == "AutoStopStart" ]]; then
		require_stopped="false"
		restart_after="true"
	elif [[ "$power_policy" == "SnapshotOnly" ]]; then
		require_stopped="false"
		restart_after="false"
	fi
	if [[ -z "$target" ]]; then
		fail_backup "$namespace" "$name" MissingTarget "spec.targetRef.name is required"
		return 0
	fi

	set_phase "$namespace" "$name" Validating Validating "Validating target ComputeInstance"

	if ! kubectl -n "$namespace" get "computeinstance/${target}" >/dev/null 2>&1; then
		fail_backup "$namespace" "$name" TargetNotFound "ComputeInstance/${target} was not found"
		return 0
	fi

	root_pvc="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.status.rootPVC}' 2>/dev/null || true)"
	target_uid="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
	source_image="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.spec.image}' 2>/dev/null || true)"
	source_size="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.spec.size}' 2>/dev/null || true)"
	source_username="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.spec.access.ssh.username}' 2>/dev/null || true)"
	source_ssh_secret="$(kubectl -n "$namespace" get "computeinstance/${target}" -o jsonpath='{.spec.access.ssh.publicKeySecretRef.name}' 2>/dev/null || true)"
	if [[ -z "$root_pvc" ]]; then
		fail_backup "$namespace" "$name" MissingRootPVC "ComputeInstance/${target} does not report status.rootPVC"
		return 0
	fi
	if [[ -z "$source_ssh_secret" || -z "$source_username" ]]; then
		fail_backup "$namespace" "$name" MissingSSHAccess "ComputeInstance/${target} must define SSH username and publicKeySecretRef"
		return 0
	fi
	if [[ -z "$source_image" ]]; then
		source_image="debian-12"
	fi
	if [[ -z "$source_size" ]]; then
		source_size="small"
	fi
	pvc_phase="$(kubectl -n "$namespace" get "pvc/${root_pvc}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$pvc_phase" != "Bound" ]]; then
		fail_backup "$namespace" "$name" RootPVCNotBound "PVC/${root_pvc} phase is ${pvc_phase:-missing}"
		return 0
	fi
	vmi_phase="$(kubectl -n "$namespace" get "vmi/${target}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ -n "$vmi_phase" && "$power_policy" == "RequireStopped" ]]; then
		fail_backup "$namespace" "$name" TargetRunning "VirtualMachineInstance/${target} exists with phase ${vmi_phase}"
		return 0
	fi
	if [[ "$mode" == "OnlineSnapshot" && -z "$vmi_phase" ]]; then
		fail_backup "$namespace" "$name" TargetNotRunning "OnlineSnapshot requires a running VirtualMachineInstance/${target}"
		return 0
	fi

	job="$(runner_job_name "$namespace" "$name")"
	velero_backup="$(backup_name "$namespace" "$name")"
	started_at="$(jsonpath "$namespace" "$name" '{.status.startedAt}')"
	if [[ -z "$started_at" ]]; then
		started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	fi
	patch_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "target": {
      "name": "${target}",
      "uid": "${target_uid}"
    },
    "rootPVC": "${root_pvc}",
    "sourceSpec": {
      "image": "${source_image}",
      "size": "${source_size}",
      "sshUsername": "${source_username}",
      "sshPublicKeySecretName": "${source_ssh_secret}"
    },
    "runnerJobName": "${job}",
    "veleroBackupName": "${velero_backup}",
    "startedAt": "${started_at}"
  }
}
EOF
	)"

	if ! kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" >/dev/null 2>&1; then
		create_runner_job "$namespace" "$name" "$target" "$velero_backup" "$job" "$retention" "$require_stopped" "$restart_after" "$mode"
	fi

	set_phase "$namespace" "$name" Running Running "Runner Job/${job} is running"

	job_succeeded="$(kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" -o jsonpath='{.status.succeeded}' 2>/dev/null || true)"
	job_failed="$(kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" -o jsonpath='{.status.failed}' 2>/dev/null || true)"
	if [[ -n "$job_failed" && "$job_failed" != "0" ]]; then
		fail_backup "$namespace" "$name" RunnerJobFailed "Runner Job/${job} failed"
		return 0
	fi
	if [[ "$job_succeeded" != "1" ]]; then
		return 0
	fi

	velero_phase="$(kubectl -n velero get "backups.velero.io/${velero_backup}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	csi_completed="$(kubectl -n velero get "backups.velero.io/${velero_backup}" -o jsonpath='{.status.csiVolumeSnapshotsCompleted}' 2>/dev/null || true)"
	if [[ "$velero_phase" != "Completed" ]]; then
		if [[ "$velero_phase" == "Failed" || "$velero_phase" == "PartiallyFailed" ]]; then
			fail_backup "$namespace" "$name" VeleroBackupFailed "Velero Backup/${velero_backup} phase is ${velero_phase}"
		fi
		return 0
	fi
	if [[ -z "$csi_completed" || "$csi_completed" == "0" ]]; then
		fail_backup "$namespace" "$name" MissingCSISnapshot "Velero Backup/${velero_backup} completed ${csi_completed:-0} CSI snapshots"
		return 0
	fi

	patch_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "phase": "Completed",
    "reason": "Completed",
    "message": "Velero Backup/${velero_backup} completed with ${csi_completed} CSI snapshot(s)",
    "csiSnapshotCount": ${csi_completed},
    "completedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "conditions": [
      {
        "type": "Ready",
        "status": "True",
        "reason": "Completed",
        "message": "Velero Backup/${velero_backup} completed with ${csi_completed} CSI snapshot(s)",
        "lastTransitionTime": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      }
    ]
  }
}
EOF
	)"
	log "${namespace}/${name}: completed Velero Backup/${velero_backup}"
}

sync_once() {
	local namespace names name

	for namespace in $WATCH_NAMESPACES; do
		names="$(kubectl -n "$namespace" get computeinstancebackups.platform.kanadome.com \
			-o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)"
		while IFS= read -r name; do
			[[ -z "$name" ]] && continue
			reconcile_backup "$namespace" "$name" || warn "${namespace}/${name}: reconcile failed"
		done <<<"$names"
	done
}

section "ComputeInstanceBackup controller"
log "watch namespaces: ${WATCH_NAMESPACES}"
while true; do
	sync_once
	sleep "$SYNC_SECONDS"
done
