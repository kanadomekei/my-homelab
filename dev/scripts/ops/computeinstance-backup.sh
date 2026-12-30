#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${COMPUTEINSTANCE_BACKUP_NAMESPACE:-vm-workloads}"
NAME="${COMPUTEINSTANCE_BACKUP_NAME:-debian-12-lan}"
BACKUP_NAME="${COMPUTEINSTANCE_BACKUP_BACKUP_NAME:-manual-computeinstance-${NAME}-$(date +%Y%m%d%H%M%S)}"
WAIT_TIMEOUT="${COMPUTEINSTANCE_BACKUP_WAIT_TIMEOUT:-30m}"
ALLOW_DISABLED="${COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED:-false}"
MODE="${COMPUTEINSTANCE_BACKUP_MODE:-StoppedSnapshot}"
RESTART_AFTER="${COMPUTEINSTANCE_BACKUP_RESTART_AFTER:-true}"
REQUIRE_STOPPED="${COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED:-false}"
BACKUP_RETENTION_OVERRIDE="${COMPUTEINSTANCE_BACKUP_RETENTION:-}"
SNAPSHOT_HELPER_POD="${COMPUTEINSTANCE_BACKUP_SNAPSHOT_HELPER_POD:-${NAME}-backup-snapshot-source}"
stopped_by_script="false"
restored_power="false"
helper_pod_created="false"

section() {
	printf '\n== %s ==\n' "$1"
}

pass() {
	printf '[PASS] %s\n' "$1"
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	exit 1
}

wait_for_resource() {
	local resource="$1"
	local seconds="$2"

	for _ in $(seq 1 "$seconds"); do
		if kubectl -n "$NAMESPACE" get "$resource" >/dev/null 2>&1; then
			return 0
		fi
		sleep 1
	done

	fail "$resource was not created in namespace $NAMESPACE"
}

wait_for_velero_backup() {
	local phase
	local details
	local timeout_value
	local timeout_unit
	local timeout_seconds
	local deadline

	if [[ ! "$WAIT_TIMEOUT" =~ ^([1-9][0-9]*)([smh])$ ]]; then
		fail "COMPUTEINSTANCE_BACKUP_WAIT_TIMEOUT must use a positive s, m, or h duration"
	fi
	timeout_value="${BASH_REMATCH[1]}"
	timeout_unit="${BASH_REMATCH[2]}"
	case "$timeout_unit" in
	s) timeout_seconds="$timeout_value" ;;
	m) timeout_seconds="$((timeout_value * 60))" ;;
	h) timeout_seconds="$((timeout_value * 3600))" ;;
	esac
	deadline="$((SECONDS + timeout_seconds))"

	while ((SECONDS < deadline)); do
		phase="$(
			timeout 10 kubectl -n velero get backups.velero.io "$BACKUP_NAME" \
				-o jsonpath='{.status.phase}' 2>/dev/null || true
		)"
		case "$phase" in
		Completed)
			return 0
			;;
		Failed | FailedValidation | PartiallyFailed)
			details="$(
				kubectl -n velero get "backups.velero.io/${BACKUP_NAME}" \
					-o jsonpath='{range .status.validationErrors[*]}{.}{"; "}{end}' 2>/dev/null || true
			)"
			details="${details%; }"
			if [[ -n "$details" ]]; then
				details=": ${details}"
			fi
			fail "Velero Backup/${BACKUP_NAME} entered terminal phase ${phase}${details}"
			;;
		esac
		sleep 5
	done

	fail "Velero Backup/${BACKUP_NAME} did not complete within ${WAIT_TIMEOUT}"
}

jsonpath() {
	kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" -o "jsonpath=$1" 2>/dev/null || true
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

restore_power_on_failure() {
	if [[ "$helper_pod_created" == "true" ]]; then
		kubectl -n "$NAMESPACE" delete "pod/${SNAPSHOT_HELPER_POD}" --ignore-not-found --wait=false >/dev/null 2>&1 || true
	fi

	if [[ "$stopped_by_script" != "true" || "$restored_power" == "true" || "$RESTART_AFTER" != "true" ]]; then
		return
	fi
	printf '[WARN] restoring ComputeInstance/%s power after failure\n' "$NAME" >&2
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Running"}}' >/dev/null 2>&1 || true
}

trap restore_power_on_failure EXIT

require_command kubectl
require_command timeout
if [[ "$MODE" != "StoppedSnapshot" && "$MODE" != "OnlineSnapshot" ]]; then
	fail "COMPUTEINSTANCE_BACKUP_MODE must be StoppedSnapshot or OnlineSnapshot"
fi
if [[ "$REQUIRE_STOPPED" != "true" && "$REQUIRE_STOPPED" != "false" ]]; then
	fail "COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED must be true or false"
fi

section "Preflight"
kubectl -n "$NAMESPACE" get "computeinstance/${NAME}" >/dev/null
kubectl -n velero get backupstoragelocation r2 >/dev/null
kubectl get volumesnapshotclass ceph-block >/dev/null

backup_enabled="$(jsonpath '{.status.backupEnabled}')"
backup_schedule="$(jsonpath '{.status.backupSchedule}')"
backup_retention="$(jsonpath '{.status.backupRetention}')"
root_pvc="$(jsonpath '{.status.rootPVC}')"
power="$(jsonpath '{.spec.power}')"
phase="$(jsonpath '{.status.phase}')"
ssh_secret="$(jsonpath '{.spec.access.ssh.publicKeySecretRef.name}')"

if [[ -z "$root_pvc" ]]; then
	fail "ComputeInstance/${NAME} does not report status.rootPVC"
fi
if [[ -z "$ssh_secret" ]]; then
	fail "ComputeInstance/${NAME} does not define spec.access.ssh.publicKeySecretRef.name"
fi
if [[ "$backup_enabled" != "true" && "$ALLOW_DISABLED" != "true" ]]; then
	fail "ComputeInstance/${NAME} backup is disabled; set COMPUTEINSTANCE_BACKUP_ALLOW_DISABLED=true to override"
fi
if [[ -n "$BACKUP_RETENTION_OVERRIDE" ]]; then
	backup_retention="$BACKUP_RETENTION_OVERRIDE"
elif [[ -z "$backup_retention" ]]; then
	backup_retention="168h"
fi
if [[ -z "$backup_schedule" ]]; then
	backup_schedule="manual"
fi
if [[ -z "$power" ]]; then
	power="Running"
fi
pass "ComputeInstance/${NAME} phase=${phase:-missing} rootPVC=${root_pvc} mode=${MODE} schedule=${backup_schedule} ttl=${backup_retention}"

section "Label root PVC"
kubectl -n "$NAMESPACE" label "pvc/${root_pvc}" \
	"platform.kanadome.com/computeinstance=${NAME}" \
	"platform.kanadome.com/backup-enabled=true" \
	"platform.kanadome.com/backup-schedule=${backup_schedule}" \
	"platform.kanadome.com/backup-retention=${backup_retention}" \
	--overwrite
pass "PVC/${root_pvc} has ComputeInstance backup labels"

section "Label SSH public key Secret"
kubectl -n "$NAMESPACE" get "secret/${ssh_secret}" >/dev/null
kubectl -n "$NAMESPACE" label "secret/${ssh_secret}" \
	"platform.kanadome.com/computeinstance=${NAME}" \
	"platform.kanadome.com/backup-enabled=true" \
	"platform.kanadome.com/backup-schedule=${backup_schedule}" \
	"platform.kanadome.com/backup-retention=${backup_retention}" \
	--overwrite
pass "Secret/${ssh_secret} has ComputeInstance backup labels"

section "Stop ComputeInstance"
if [[ "$MODE" == "OnlineSnapshot" ]]; then
	kubectl -n "$NAMESPACE" get "vmi/${NAME}" >/dev/null
	pass "VirtualMachineInstance/${NAME} is running; online snapshot will not stop it"
elif kubectl -n "$NAMESPACE" get "vmi/${NAME}" >/dev/null 2>&1; then
	if [[ "$REQUIRE_STOPPED" == "true" ]]; then
		fail "VirtualMachineInstance/${NAME} is running; COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED=true refuses to stop it"
	fi
	# Set before the patch, so a failed stop still restores the power state.
	stopped_by_script="true"
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Stopped"}}'
	kubectl -n "$NAMESPACE" wait "vmi/${NAME}" --for=delete --timeout=10m
	pass "VirtualMachineInstance/${NAME} stopped"
else
	pass "VirtualMachineInstance/${NAME} is already absent"
fi

if [[ "$MODE" == "StoppedSnapshot" ]]; then
	section "Create snapshot source Pod"
	kubectl -n "$NAMESPACE" delete "pod/${SNAPSHOT_HELPER_POD}" --ignore-not-found --wait=true
	kubectl -n "$NAMESPACE" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${SNAPSHOT_HELPER_POD}
  labels:
    platform.kanadome.com/computeinstance: ${NAME}
    platform.kanadome.com/backup-enabled: "true"
    platform.kanadome.com/backup-schedule: ${backup_schedule}
    platform.kanadome.com/backup-retention: ${backup_retention}
    platform.kanadome.com/backup-helper: "true"
spec:
  restartPolicy: Always
  securityContext:
    runAsUser: 65532
    runAsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: snapshot-source
      image: busybox:1.36.1
      command: ["sh", "-c", "sleep 3600"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
      volumeMounts:
        - name: rootdisk
          mountPath: /mnt/rootdisk
          readOnly: true
  volumes:
    - name: rootdisk
      persistentVolumeClaim:
        claimName: ${root_pvc}
        readOnly: true
EOF
	helper_pod_created="true"
	kubectl -n "$NAMESPACE" wait "pod/${SNAPSHOT_HELPER_POD}" \
		--for=condition=Ready \
		--timeout=5m
	pass "Pod/${SNAPSHOT_HELPER_POD} is mounting PVC/${root_pvc} read-only for Velero CSI discovery"
else
	pass "OnlineSnapshot skips snapshot source Pod; Velero snapshots the labeled running root PVC"
fi

section "Create Velero Backup"
kubectl apply -f - <<EOF
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: ${BACKUP_NAME}
  namespace: velero
  labels:
    platform.kanadome.com/computeinstance: ${NAME}
    platform.kanadome.com/backup-schedule: ${backup_schedule}
    platform.kanadome.com/backup-retention: ${backup_retention}
spec:
  storageLocation: r2
  ttl: ${backup_retention}
  includedNamespaces:
    - ${NAMESPACE}
  labelSelector:
    matchLabels:
      platform.kanadome.com/computeinstance: ${NAME}
  snapshotVolumes: true
  defaultVolumesToFsBackup: false
EOF

wait_for_velero_backup
kubectl -n velero get "backups.velero.io/${BACKUP_NAME}" \
	-o custom-columns='NAME:.metadata.name,PHASE:.status.phase,CSI_ATTEMPTED:.status.csiVolumeSnapshotsAttempted,CSI_COMPLETED:.status.csiVolumeSnapshotsCompleted'
csi_completed="$(
	kubectl -n velero get "backups.velero.io/${BACKUP_NAME}" \
		-o jsonpath='{.status.csiVolumeSnapshotsCompleted}' 2>/dev/null || true
)"
if [[ -z "$csi_completed" || "$csi_completed" == "0" ]]; then
	fail "Velero Backup/${BACKUP_NAME} did not complete any CSI volume snapshots"
fi
pass "Velero Backup/${BACKUP_NAME} completed"

if [[ "$helper_pod_created" == "true" ]]; then
	section "Delete snapshot source Pod"
	kubectl -n "$NAMESPACE" delete "pod/${SNAPSHOT_HELPER_POD}" --wait=true
	helper_pod_created="false"
	pass "Pod/${SNAPSHOT_HELPER_POD} deleted"
fi

section "Restore power state"
if [[ "$MODE" == "OnlineSnapshot" ]]; then
	pass "ComputeInstance/${NAME} remained online"
elif [[ "$power" == "Running" && "$RESTART_AFTER" == "true" ]]; then
	kubectl -n "$NAMESPACE" patch "computeinstance/${NAME}" \
		--type=merge \
		-p '{"spec":{"power":"Running"}}'
	wait_for_resource "vmi/${NAME}" 600
	kubectl -n "$NAMESPACE" wait "vmi/${NAME}" --for=condition=Ready --timeout=10m
	restored_power="true"
	pass "ComputeInstance/${NAME} restarted"
else
	pass "ComputeInstance/${NAME} left stopped"
fi

section "Evidence"
printf 'backup=%s\nnamespace=%s\ncomputeinstance=%s\nrootPVC=%s\nschedule=%s\nretention=%s\n' \
	"$BACKUP_NAME" "$NAMESPACE" "$NAME" "$root_pvc" "$backup_schedule" "$backup_retention"
