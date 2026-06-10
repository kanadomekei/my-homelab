#!/usr/bin/env bash
set -euo pipefail

WATCH_NAMESPACES="${COMPUTEINSTANCE_RESTORE_CONTROLLER_NAMESPACES:-vm-workloads}"
CONTROLLER_NAMESPACE="${COMPUTEINSTANCE_RESTORE_CONTROLLER_NAMESPACE:-computeinstance-automation}"
RUNNER_SERVICE_ACCOUNT="${COMPUTEINSTANCE_RESTORE_CONTROLLER_RUNNER_SERVICE_ACCOUNT:-computeinstance-backup}"
RUNNER_IMAGE="${COMPUTEINSTANCE_RESTORE_CONTROLLER_RUNNER_IMAGE:-alpine/k8s:1.34.1}"
RUNNER_SCRIPT="${COMPUTEINSTANCE_RESTORE_CONTROLLER_RUNNER_SCRIPT:-/opt/computeinstance-backup/computeinstance-restore.sh}"
SYNC_SECONDS="${COMPUTEINSTANCE_RESTORE_CONTROLLER_SYNC_SECONDS:-30}"
FINALIZER="platform.kanadome.com/computeinstance-restore"

section() {
	printf '\n== %s ==\n' "$1"
}

log() {
	printf '[INFO] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

restore_jsonpath() {
	local namespace="$1"
	local name="$2"
	local path="$3"
	kubectl -n "$namespace" get "computeinstancerestore/${name}" -o "jsonpath=${path}" 2>/dev/null || true
}

backup_jsonpath() {
	local namespace="$1"
	local name="$2"
	local path="$3"
	kubectl -n "$namespace" get "computeinstancebackup/${name}" -o "jsonpath=${path}" 2>/dev/null || true
}

patch_restore_status() {
	local namespace="$1"
	local name="$2"
	local payload="$3"

	kubectl -n "$namespace" patch "computeinstancerestore/${name}" \
		--subresource=status \
		--type=merge \
		-p "$payload" >/dev/null
}

set_restore_phase() {
	local namespace="$1"
	local name="$2"
	local phase="$3"
	local reason="${4:-}"
	local message="${5:-}"
	local status="False"

	if [[ "$phase" == "Completed" ]]; then
		status="True"
	fi

	patch_restore_status "$namespace" "$name" "$(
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

fail_restore() {
	local namespace="$1"
	local name="$2"
	local reason="$3"
	local message="$4"

	warn "${namespace}/${name}: ${reason}: ${message}"
	set_restore_phase "$namespace" "$name" Failed "$reason" "$message"
}

ensure_restore_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers

	finalizers="$(kubectl -n "$namespace" get "computeinstancerestore/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	if [[ " ${finalizers} " == *" ${FINALIZER} "* ]]; then
		return 0
	fi

	kubectl -n "$namespace" patch "computeinstancerestore/${name}" \
		--type=json \
		-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers\",\"value\":[\"${FINALIZER}\"]}]" >/dev/null 2>&1 ||
		kubectl -n "$namespace" patch "computeinstancerestore/${name}" \
			--type=json \
			-p="[{\"op\":\"add\",\"path\":\"/metadata/finalizers/-\",\"value\":\"${FINALIZER}\"}]" >/dev/null
}

remove_restore_finalizer() {
	local namespace="$1"
	local name="$2"
	local finalizers index

	read -r -a finalizers <<<"$(kubectl -n "$namespace" get "computeinstancerestore/${name}" -o jsonpath='{.metadata.finalizers[*]}' 2>/dev/null || true)"
	for index in "${!finalizers[@]}"; do
		if [[ "${finalizers[$index]}" == "$FINALIZER" ]]; then
			kubectl -n "$namespace" patch "computeinstancerestore/${name}" \
				--type=json \
				-p="[{\"op\":\"remove\",\"path\":\"/metadata/finalizers/${index}\"}]" >/dev/null 2>&1 || true
			return 0
		fi
	done
}

restore_name() {
	local namespace="$1"
	local name="$2"
	printf 'computeinstancerestore-%s-%s' "$namespace" "$name" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-63 |
		sed -E 's/-+$//'
}

runner_job_name() {
	local namespace="$1"
	local name="$2"
	printf 'cir-%s-%s' "$namespace" "$name" |
		tr '[:upper:]_' '[:lower:]-' |
		sed -E 's/[^a-z0-9-]+/-/g; s/^-+//; s/-+$//' |
		cut -c1-63 |
		sed -E 's/-+$//'
}

cleanup_restore_runner_job() {
	local namespace="$1"
	local name="$2"
	local job

	job="$(restore_jsonpath "$namespace" "$name" '{.status.runnerJobName}')"
	if [[ -z "$job" ]]; then
		job="$(runner_job_name "$namespace" "$name")"
	fi

	kubectl -n "$CONTROLLER_NAMESPACE" delete "job/${job}" \
		--ignore-not-found \
		--wait=false >/dev/null 2>&1 || true
}

create_restore_runner_job() {
	local namespace="$1"
	local name="$2"
	local backup_name="$3"
	local velero_backup="$4"
	local source_name="$5"
	local source_root_pvc="$6"
	local target_namespace="$7"
	local target_name="$8"
	local velero_restore="$9"
	local job="${10}"
	local source_image="${11}"
	local source_size="${12}"
	local source_username="${13}"
	local source_ssh_secret="${14}"

	kubectl -n "$CONTROLLER_NAMESPACE" apply -f - <<EOF
apiVersion: batch/v1
kind: Job
metadata:
  name: ${job}
  labels:
    app.kubernetes.io/name: computeinstance-restore
    app.kubernetes.io/part-of: computeinstance-backup-automation
    platform.kanadome.com/computeinstance-restore: ${name}
    platform.kanadome.com/computeinstance-restore-namespace: ${namespace}
spec:
  backoffLimit: 0
  template:
    metadata:
      labels:
        app.kubernetes.io/name: computeinstance-restore
        app.kubernetes.io/part-of: computeinstance-backup-automation
        platform.kanadome.com/computeinstance-restore: ${name}
        platform.kanadome.com/computeinstance-restore-namespace: ${namespace}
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
        - name: restore
          image: ${RUNNER_IMAGE}
          imagePullPolicy: IfNotPresent
          command:
            - /bin/bash
            - ${RUNNER_SCRIPT}
          env:
            - name: HOME
              value: /tmp
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_NAMESPACE
              value: ${namespace}
            - name: COMPUTEINSTANCE_RESTORE_BACKUP_REQUEST_NAME
              value: ${backup_name}
            - name: COMPUTEINSTANCE_RESTORE_BACKUP_NAME
              value: ${velero_backup}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_NAME
              value: ${source_name}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_ROOT_PVC
              value: ${source_root_pvc}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_IMAGE
              value: ${source_image}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_SIZE
              value: ${source_size}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_SSH_USERNAME
              value: ${source_username}
            - name: COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET
              value: ${source_ssh_secret}
            - name: COMPUTEINSTANCE_RESTORE_NAMESPACE
              value: ${target_namespace}
            - name: COMPUTEINSTANCE_RESTORE_NAME
              value: ${target_name}
            - name: COMPUTEINSTANCE_RESTORE_RESTORE_NAME
              value: ${velero_restore}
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

reconcile_restore() {
	local namespace="$1"
	local name="$2"
	local deletion_timestamp phase backup_name target_namespace target_name target_power lan_enabled backup_phase velero_backup source_name source_root_pvc source_image source_size source_username source_ssh_secret source_uid job velero_restore started_at job_succeeded job_failed restore_phase target_root_pvc target_pvc_phase target_vm_run_strategy target_vmi_name

	deletion_timestamp="$(kubectl -n "$namespace" get "computeinstancerestore/${name}" -o jsonpath='{.metadata.deletionTimestamp}' 2>/dev/null || true)"
	if [[ -n "$deletion_timestamp" ]]; then
		cleanup_restore_runner_job "$namespace" "$name"
		remove_restore_finalizer "$namespace" "$name"
		return 0
	fi

	ensure_restore_finalizer "$namespace" "$name"

	phase="$(restore_jsonpath "$namespace" "$name" '{.status.phase}')"
	if [[ "$phase" == "Completed" || "$phase" == "Failed" ]]; then
		return 0
	fi

	backup_name="$(restore_jsonpath "$namespace" "$name" '{.spec.source.backupRef.name}')"
	target_namespace="$(restore_jsonpath "$namespace" "$name" '{.spec.target.namespace}')"
	target_name="$(restore_jsonpath "$namespace" "$name" '{.spec.target.name}')"
	target_power="$(restore_jsonpath "$namespace" "$name" '{.spec.target.power}')"
	lan_enabled="$(restore_jsonpath "$namespace" "$name" '{.spec.target.lan.enabled}')"
	if [[ -z "$target_power" ]]; then
		target_power="Stopped"
	fi
	if [[ -z "$lan_enabled" ]]; then
		lan_enabled="false"
	fi

	if [[ -z "$backup_name" ]]; then
		fail_restore "$namespace" "$name" MissingBackup "spec.source.backupRef.name is required"
		return 0
	fi
	if [[ -z "$target_namespace" || -z "$target_name" ]]; then
		fail_restore "$namespace" "$name" MissingTarget "spec.target.namespace and spec.target.name are required"
		return 0
	fi
	if [[ "$target_namespace" == "$namespace" ]]; then
		fail_restore "$namespace" "$name" UnsafeTargetNamespace "target namespace must differ from restore request namespace"
		return 0
	fi
	if [[ "$target_power" != "Stopped" ]]; then
		fail_restore "$namespace" "$name" InvalidPower "ComputeInstanceRestore MVP only supports target.power=Stopped"
		return 0
	fi
	if [[ "$lan_enabled" != "false" ]]; then
		fail_restore "$namespace" "$name" InvalidLANExposure "ComputeInstanceRestore MVP requires target.lan.enabled=false"
		return 0
	fi

	set_restore_phase "$namespace" "$name" Validating Validating "Validating source ComputeInstanceBackup"

	if ! kubectl -n "$namespace" get "computeinstancebackup/${backup_name}" >/dev/null 2>&1; then
		fail_restore "$namespace" "$name" BackupNotFound "ComputeInstanceBackup/${backup_name} was not found"
		return 0
	fi
	backup_phase="$(backup_jsonpath "$namespace" "$backup_name" '{.status.phase}')"
	if [[ "$backup_phase" != "Completed" ]]; then
		fail_restore "$namespace" "$name" BackupNotCompleted "ComputeInstanceBackup/${backup_name} phase is ${backup_phase:-missing}"
		return 0
	fi
	velero_backup="$(backup_jsonpath "$namespace" "$backup_name" '{.status.veleroBackupName}')"
	source_name="$(backup_jsonpath "$namespace" "$backup_name" '{.status.target.name}')"
	source_uid="$(backup_jsonpath "$namespace" "$backup_name" '{.status.target.uid}')"
	source_root_pvc="$(backup_jsonpath "$namespace" "$backup_name" '{.status.rootPVC}')"
	source_image="$(backup_jsonpath "$namespace" "$backup_name" '{.status.sourceSpec.image}')"
	source_size="$(backup_jsonpath "$namespace" "$backup_name" '{.status.sourceSpec.size}')"
	source_username="$(backup_jsonpath "$namespace" "$backup_name" '{.status.sourceSpec.sshUsername}')"
	source_ssh_secret="$(backup_jsonpath "$namespace" "$backup_name" '{.status.sourceSpec.sshPublicKeySecretName}')"
	if [[ -z "$velero_backup" || -z "$source_name" || -z "$source_root_pvc" ]]; then
		fail_restore "$namespace" "$name" IncompleteBackupStatus "Backup status must include target, rootPVC, and veleroBackupName"
		return 0
	fi
	if ! kubectl -n velero get "backups.velero.io/${velero_backup}" >/dev/null 2>&1; then
		fail_restore "$namespace" "$name" VeleroBackupNotFound "Velero Backup/${velero_backup} was not found"
		return 0
	fi
	if [[ -z "$source_image" && -n "$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.image}' 2>/dev/null || true)" ]]; then
		source_image="$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.image}' 2>/dev/null || true)"
	fi
	if [[ -z "$source_size" && -n "$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.size}' 2>/dev/null || true)" ]]; then
		source_size="$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.size}' 2>/dev/null || true)"
	fi
	if [[ -z "$source_username" ]]; then
		source_username="$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.access.ssh.username}' 2>/dev/null || true)"
	fi
	if [[ -z "$source_ssh_secret" ]]; then
		source_ssh_secret="$(kubectl -n "$namespace" get "computeinstance/${source_name}" -o jsonpath='{.spec.access.ssh.publicKeySecretRef.name}' 2>/dev/null || true)"
	fi
	if [[ -z "$source_image" ]]; then
		source_image="debian-12"
	fi
	if [[ -z "$source_size" ]]; then
		source_size="small"
	fi
	if [[ -z "$source_username" || -z "$source_ssh_secret" ]]; then
		fail_restore "$namespace" "$name" IncompleteBackupSourceSpec "Backup status must include sourceSpec SSH username and public key Secret name"
		return 0
	fi

	job="$(runner_job_name "$namespace" "$name")"
	velero_restore="$(restore_name "$namespace" "$name")"
	started_at="$(restore_jsonpath "$namespace" "$name" '{.status.startedAt}')"
	if [[ -z "$started_at" ]]; then
		started_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	fi
	patch_restore_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "source": {
      "namespace": "${namespace}",
      "backupName": "${backup_name}",
      "veleroBackupName": "${velero_backup}",
      "computeInstanceName": "${source_name}",
      "rootPVC": "${source_root_pvc}",
      "image": "${source_image}",
      "size": "${source_size}",
      "sshUsername": "${source_username}",
      "sshPublicKeySecretName": "${source_ssh_secret}"
    },
    "target": {
      "namespace": "${target_namespace}",
      "computeInstanceName": "${target_name}",
      "power": "Stopped"
    },
    "runnerJobName": "${job}",
    "veleroRestoreName": "${velero_restore}",
    "startedAt": "${started_at}"
  }
}
EOF
	)"

	if ! kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" >/dev/null 2>&1; then
		create_restore_runner_job "$namespace" "$name" "$backup_name" "$velero_backup" "$source_name" "$source_root_pvc" "$target_namespace" "$target_name" "$velero_restore" "$job" "$source_image" "$source_size" "$source_username" "$source_ssh_secret"
	fi

	set_restore_phase "$namespace" "$name" RestoringPVC RestoringPVC "Runner Job/${job} is restoring the root PVC"

	job_succeeded="$(kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" -o jsonpath='{.status.succeeded}' 2>/dev/null || true)"
	job_failed="$(kubectl -n "$CONTROLLER_NAMESPACE" get "job/${job}" -o jsonpath='{.status.failed}' 2>/dev/null || true)"
	if [[ -n "$job_failed" && "$job_failed" != "0" ]]; then
		fail_restore "$namespace" "$name" RunnerJobFailed "Runner Job/${job} failed"
		return 0
	fi
	if [[ "$job_succeeded" != "1" ]]; then
		return 0
	fi

	restore_phase="$(kubectl -n velero get "restores.velero.io/${velero_restore}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$restore_phase" != "Completed" ]]; then
		if [[ "$restore_phase" == "Failed" || "$restore_phase" == "PartiallyFailed" ]]; then
			fail_restore "$namespace" "$name" VeleroRestoreFailed "Velero Restore/${velero_restore} phase is ${restore_phase}"
		fi
		return 0
	fi

	set_restore_phase "$namespace" "$name" CreatingStoppedVM CreatingStoppedVM "Verifying stopped ComputeInstance/${target_name}"
	target_root_pvc="$(kubectl -n "$target_namespace" get "computeinstance/${target_name}" -o jsonpath='{.spec.storage.existingRootPVC}' 2>/dev/null || true)"
	if [[ -z "$target_root_pvc" ]]; then
		fail_restore "$namespace" "$name" TargetComputeInstanceNotFound "ComputeInstance/${target_name} does not exist or has no existingRootPVC"
		return 0
	fi
	target_pvc_phase="$(kubectl -n "$target_namespace" get "pvc/${target_root_pvc}" -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$target_pvc_phase" != "Bound" ]]; then
		fail_restore "$namespace" "$name" RestoredPVCNotBound "PVC/${target_root_pvc} phase is ${target_pvc_phase:-missing}"
		return 0
	fi
	target_vm_run_strategy="$(kubectl -n "$target_namespace" get "virtualmachine.kubevirt.io/${target_name}" -o jsonpath='{.spec.runStrategy}' 2>/dev/null || true)"
	if [[ "$target_vm_run_strategy" != "Halted" ]]; then
		fail_restore "$namespace" "$name" TargetVirtualMachineNotStopped "VirtualMachine/${target_name} runStrategy is ${target_vm_run_strategy:-missing}"
		return 0
	fi
	target_vmi_name="$(kubectl -n "$target_namespace" get "virtualmachineinstance.kubevirt.io/${target_name}" -o jsonpath='{.metadata.name}' 2>/dev/null || true)"
	if [[ -n "$target_vmi_name" ]]; then
		fail_restore "$namespace" "$name" TargetVirtualMachineInstanceRunning "VirtualMachineInstance/${target_name} exists; restored VM must stay stopped"
		return 0
	fi

	patch_restore_status "$namespace" "$name" "$(
		cat <<EOF
{
  "status": {
    "phase": "Completed",
    "reason": "Completed",
    "message": "Velero Restore/${velero_restore} completed and ComputeInstance/${target_name} was created stopped",
    "target": {
      "namespace": "${target_namespace}",
      "computeInstanceName": "${target_name}",
      "rootPVC": "${target_root_pvc}",
      "power": "Stopped"
    },
    "completedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "conditions": [
      {
        "type": "Ready",
        "status": "True",
        "reason": "Completed",
        "message": "Velero Restore/${velero_restore} completed and ComputeInstance/${target_name} was created stopped",
        "lastTransitionTime": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      }
    ]
  }
}
EOF
	)"
	log "${namespace}/${name}: completed Velero Restore/${velero_restore}"
}

sync_once() {
	local namespace names name

	for namespace in $WATCH_NAMESPACES; do
		names="$(kubectl -n "$namespace" get computeinstancerestores.platform.kanadome.com \
			-o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)"
		while IFS= read -r name; do
			[[ -z "$name" ]] && continue
			reconcile_restore "$namespace" "$name" || warn "${namespace}/${name}: reconcile failed"
		done <<<"$names"
	done
}

section "ComputeInstanceRestore controller"
log "watch namespaces: ${WATCH_NAMESPACES}"
while true; do
	sync_once
	sleep "$SYNC_SECONDS"
done
