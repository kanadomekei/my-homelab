#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NAMESPACE="${COMPUTEINSTANCE_SMOKE_NAMESPACE:-vm-workloads}"
VM_NAME="${COMPUTEINSTANCE_SMOKE_NAME:-debian-12-test}"
SECRET_NAME="${COMPUTEINSTANCE_SMOKE_SECRET_NAME:-${VM_NAME}-ssh-public-key}"
USERNAME="${COMPUTEINSTANCE_SMOKE_USERNAME:-validator}"
IMAGE="${COMPUTEINSTANCE_SMOKE_IMAGE:-debian-12}"
SIZE="${COMPUTEINSTANCE_SMOKE_SIZE:-small}"
ROOT_SIZE="${COMPUTEINSTANCE_SMOKE_ROOT_SIZE:-16Gi}"
DELETION_POLICY="${COMPUTEINSTANCE_SMOKE_DELETION_POLICY:-Delete}"
INSTANCE_TIMEOUT="${COMPUTEINSTANCE_SMOKE_INSTANCE_TIMEOUT:-20m}"
VM_TIMEOUT="${COMPUTEINSTANCE_SMOKE_VM_TIMEOUT:-15m}"
DELETE_TIMEOUT_SECONDS="${COMPUTEINSTANCE_SMOKE_DELETE_TIMEOUT_SECONDS:-600}"
SSH_TIMEOUT_SECONDS="${COMPUTEINSTANCE_SMOKE_SSH_TIMEOUT_SECONDS:-600}"
KEEP_ON_FAILURE="${COMPUTEINSTANCE_SMOKE_KEEP_ON_FAILURE:-false}"
BACKUP_ENABLED="${COMPUTEINSTANCE_SMOKE_BACKUP_ENABLED:-false}"
BACKUP_SCHEDULE="${COMPUTEINSTANCE_SMOKE_BACKUP_SCHEDULE:-manual}"
BACKUP_RETENTION="${COMPUTEINSTANCE_SMOKE_BACKUP_RETENTION:-168h}"
LIFECYCLE_CHECK="${COMPUTEINSTANCE_SMOKE_LIFECYCLE_CHECK:-false}"
LIFECYCLE_RESIZE_SIZE="${COMPUTEINSTANCE_SMOKE_LIFECYCLE_RESIZE_SIZE:-}"

tmpdir=""
created_resources="false"
cleanup_done="false"
lan_ip=""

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

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

image_datasource() {
	case "$1" in
	debian-12) printf 'debian-12-genericcloud-amd64' ;;
	ubuntu-24.04) printf 'ubuntu-24-04-noble-cloudimg-amd64' ;;
	fedora-44) printf 'fedora-44-cloud-base-amd64' ;;
	nixos-26.05) printf 'nixos-26-05-cloudinit-amd64' ;;
	*) fail "unsupported COMPUTEINSTANCE_SMOKE_IMAGE: $1" ;;
	esac
}

cleanup_on_failure() {
	if [[ -n "$tmpdir" ]]; then
		rm -rf "$tmpdir"
	fi

	if [[ "$created_resources" != "true" || "$cleanup_done" == "true" ]]; then
		return
	fi

	if [[ "$KEEP_ON_FAILURE" == "true" ]]; then
		printf '[WARN] keeping smoke resources for inspection\n' >&2
		return
	fi

	kubectl -n "$NAMESPACE" delete "computeinstance/$VM_NAME" --ignore-not-found --wait=false >/dev/null 2>&1 || true
	kubectl -n "$NAMESPACE" delete "secret/$SECRET_NAME" --ignore-not-found >/dev/null 2>&1 || true
	kubectl -n "$NAMESPACE" delete "datavolume/${VM_NAME}-root" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}

ensure_absent() {
	local resource="$1"
	if kubectl -n "$NAMESPACE" get "$resource" >/dev/null 2>&1; then
		fail "$resource already exists in namespace $NAMESPACE"
	fi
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

wait_for_absent() {
	local resource="$1"
	local seconds="$2"

	for _ in $(seq 1 "$seconds"); do
		if ! kubectl -n "$NAMESPACE" get "$resource" >/dev/null 2>&1; then
			return 0
		fi
		sleep 1
	done

	return 1
}

wait_for_lb_ip() {
	local seconds="$1"

	for _ in $(seq 1 "$seconds"); do
		lan_ip="$(
			kubectl -n "$NAMESPACE" get "svc/${VM_NAME}-ssh" \
				-o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true
		)"
		if [[ -n "$lan_ip" ]]; then
			return 0
		fi
		sleep 1
	done

	fail "service/${VM_NAME}-ssh did not receive a LoadBalancer IP"
}

ssh_remote() {
	ssh \
		-i "$tmpdir/id_ed25519" \
		-o BatchMode=yes \
		-o ConnectTimeout=5 \
		-o IdentitiesOnly=yes \
		-o StrictHostKeyChecking=no \
		-o UserKnownHostsFile=/dev/null \
		"${USERNAME}@${lan_ip}" \
		"$@"
}

wait_for_ssh() {
	local attempts
	attempts=$((SSH_TIMEOUT_SECONDS / 5))
	if ((attempts < 1)); then
		attempts=1
	fi

	for _ in $(seq 1 "$attempts"); do
		if ssh_remote true >/dev/null 2>&1; then
			return 0
		fi
		sleep 5
	done

	kubectl -n "$NAMESPACE" get vm,vmi,pod,svc,endpoints -o wide
	fail "SSH did not become ready on ${USERNAME}@${lan_ip}"
}

trap cleanup_on_failure EXIT

cd "$ROOT_DIR"

require_command kubectl
require_command ssh
require_command ssh-keygen

if [[ "$VM_NAME" == "debian-12-lan" ]]; then
	fail "refusing to use persistent VM name debian-12-lan"
fi
if [[ "$DELETION_POLICY" != "Delete" && "$DELETION_POLICY" != "Retain" ]]; then
	fail "COMPUTEINSTANCE_SMOKE_DELETION_POLICY must be Delete or Retain"
fi
if [[ "$BACKUP_ENABLED" != "true" && "$BACKUP_ENABLED" != "false" ]]; then
	fail "COMPUTEINSTANCE_SMOKE_BACKUP_ENABLED must be true or false"
fi
if [[ "$LIFECYCLE_CHECK" != "true" && "$LIFECYCLE_CHECK" != "false" ]]; then
	fail "COMPUTEINSTANCE_SMOKE_LIFECYCLE_CHECK must be true or false"
fi
case "$LIFECYCLE_RESIZE_SIZE" in
"" | small | medium | large) ;;
*) fail "COMPUTEINSTANCE_SMOKE_LIFECYCLE_RESIZE_SIZE must be small, medium, or large" ;;
esac
case "$BACKUP_SCHEDULE" in
manual | daily | weekly | monthly) ;;
*) fail "COMPUTEINSTANCE_SMOKE_BACKUP_SCHEDULE must be manual, daily, weekly, or monthly" ;;
esac
case "$BACKUP_RETENTION" in
24h | 168h | 672h | 2160h) ;;
*) fail "COMPUTEINSTANCE_SMOKE_BACKUP_RETENTION must be 24h, 168h, 672h, or 2160h" ;;
esac
IMAGE_DATASOURCE="$(image_datasource "$IMAGE")"

section "Preflight"
kubectl get namespace "$NAMESPACE" >/dev/null
kubectl get xrd computeinstances.platform.kanadome.com >/dev/null
kubectl get composition standard-computeinstance >/dev/null
kubectl -n vm-images get "datasource/${IMAGE_DATASOURCE}" >/dev/null

ensure_absent "computeinstance/$VM_NAME"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-root-datavolume"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm"
ensure_absent "secret/$SECRET_NAME"
ensure_absent "secret/${VM_NAME}-cloudinit"
ensure_absent "svc/${VM_NAME}-ssh"
ensure_absent "vm/$VM_NAME"
ensure_absent "vmi/$VM_NAME"
ensure_absent "datavolume/${VM_NAME}-root"
ensure_absent "pvc/${VM_NAME}-root"
pass "smoke resource names are available"

tmpdir="$(mktemp -d)"

section "Generate temporary SSH key"
ssh-keygen -t ed25519 -N "" -f "$tmpdir/id_ed25519" -C "computeinstance-smoke-${VM_NAME}" >/dev/null
public_key="$(<"$tmpdir/id_ed25519.pub")"
pass "temporary key generated"

section "Create disposable ComputeInstance"
kubectl -n "$NAMESPACE" create secret generic "$SECRET_NAME" \
	--from-literal="key1=$public_key" \
	--dry-run=client -o yaml | kubectl apply -f -

kubectl -n "$NAMESPACE" apply -f - <<EOF
apiVersion: platform.kanadome.com/v1alpha1
kind: ComputeInstance
metadata:
  name: ${VM_NAME}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: computeinstance-smoke-test
spec:
  image: ${IMAGE}
  size: ${SIZE}
  storage:
    root: ${ROOT_SIZE}
    deletionPolicy: ${DELETION_POLICY}
  access:
    ssh:
      username: ${USERNAME}
      publicKeySecretRef:
        name: ${SECRET_NAME}
    lan:
      enabled: true
      ipMode: Auto
  power: Running
  backup:
    enabled: ${BACKUP_ENABLED}
    schedule: ${BACKUP_SCHEDULE}
    retention: ${BACKUP_RETENTION}
EOF
created_resources="true"

section "Wait for Crossplane generated resources"
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" 180
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-root-datavolume" 180
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm" 180
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh" 180

kubectl -n "$NAMESPACE" wait "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" \
	--for=condition=Ready \
	--timeout="$INSTANCE_TIMEOUT"
kubectl -n "$NAMESPACE" wait "objects.kubernetes.m.crossplane.io/${VM_NAME}-root-datavolume" \
	--for=condition=Ready \
	--timeout="$INSTANCE_TIMEOUT"
kubectl -n "$NAMESPACE" wait "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm" \
	--for=condition=Ready \
	--timeout="$INSTANCE_TIMEOUT"
kubectl -n "$NAMESPACE" wait "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh" \
	--for=condition=Ready \
	--timeout="$INSTANCE_TIMEOUT"
kubectl -n "$NAMESPACE" wait "computeinstance/$VM_NAME" \
	--for=condition=Ready \
	--timeout="$INSTANCE_TIMEOUT"
pass "ComputeInstance and Crossplane Objects are Ready"

section "Verify ComputeInstance status"
status_root_pvc="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.rootPVC}')"
status_disk_policy="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.diskDeletionPolicy}')"
status_root_disk_source="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.rootDiskSource}')"
status_root_disk_managed="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.rootDiskManaged}')"
status_root_disk_retained="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.rootDiskRetainedOnDelete}')"
status_vm_ready="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.vmReady}')"
status_ssh_ready="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.sshReady}')"
status_restart_required="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.restartRequired}')"
status_backup_enabled="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.backupEnabled}')"
status_backup_schedule="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.backupSchedule}')"
status_backup_retention="$(kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" -o jsonpath='{.status.backupRetention}')"
expected_root_disk_retained="false"
if [[ "$DELETION_POLICY" == "Retain" ]]; then
	expected_root_disk_retained="true"
fi

[[ "$status_root_pvc" == "${VM_NAME}-root" ]] || fail "status.rootPVC is ${status_root_pvc:-missing}"
[[ "$status_disk_policy" == "$DELETION_POLICY" ]] || fail "status.diskDeletionPolicy is ${status_disk_policy:-missing}, expected $DELETION_POLICY"
[[ "$status_root_disk_source" == "Generated" ]] || fail "status.rootDiskSource is ${status_root_disk_source:-missing}, expected Generated"
[[ "$status_root_disk_managed" == "true" ]] || fail "status.rootDiskManaged is ${status_root_disk_managed:-missing}, expected true"
[[ "$status_root_disk_retained" == "$expected_root_disk_retained" ]] || fail "status.rootDiskRetainedOnDelete is ${status_root_disk_retained:-missing}, expected $expected_root_disk_retained"
[[ "$status_vm_ready" == "true" ]] || fail "status.vmReady is ${status_vm_ready:-missing}"
[[ "$status_ssh_ready" == "true" ]] || fail "status.sshReady is ${status_ssh_ready:-missing}"
[[ "$status_restart_required" == "false" ]] || fail "status.restartRequired is ${status_restart_required:-missing}"
[[ "$status_backup_enabled" == "$BACKUP_ENABLED" ]] || fail "status.backupEnabled is ${status_backup_enabled:-missing}, expected $BACKUP_ENABLED"
[[ "$status_backup_schedule" == "$BACKUP_SCHEDULE" ]] || fail "status.backupSchedule is ${status_backup_schedule:-missing}, expected $BACKUP_SCHEDULE"
[[ "$status_backup_retention" == "$BACKUP_RETENTION" ]] || fail "status.backupRetention is ${status_backup_retention:-missing}, expected $BACKUP_RETENTION"
pass "ComputeInstance status exposes lifecycle, storage, and backup fields"

section "Wait for VM runtime"
wait_for_resource "vmi/$VM_NAME" 180
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
	--for=jsonpath='{.status.phase}'=Running \
	--timeout="$VM_TIMEOUT"
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
	--for=condition=Ready \
	--timeout="$VM_TIMEOUT"
kubectl -n "$NAMESPACE" wait "pvc/${VM_NAME}-root" \
	--for=jsonpath='{.status.phase}'=Bound \
	--timeout="$VM_TIMEOUT"
wait_for_lb_ip 300
pass "VM is Running and Ready with SSH IP $lan_ip"

section "Verify root disk clone"
root_dv_source_kind="$(
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" \
		-o jsonpath='{.spec.sourceRef.kind}'
)"
root_dv_source_name="$(
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" \
		-o jsonpath='{.spec.sourceRef.name}'
)"
root_dv_source_namespace="$(
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" \
		-o jsonpath='{.spec.sourceRef.namespace}'
)"
root_dv_storage_class="$(
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" \
		-o jsonpath='{.spec.storage.storageClassName}'
)"
root_dv_volume_mode="$(
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" \
		-o jsonpath='{.spec.storage.volumeMode}'
)"
root_pvc_storage_class="$(
	kubectl -n "$NAMESPACE" get "pvc/${VM_NAME}-root" \
		-o jsonpath='{.spec.storageClassName}'
)"
root_pvc_volume_mode="$(
	kubectl -n "$NAMESPACE" get "pvc/${VM_NAME}-root" \
		-o jsonpath='{.spec.volumeMode}'
)"

[[ "$root_dv_source_kind" == "DataSource" ]] || fail "root DataVolume sourceRef.kind is ${root_dv_source_kind:-missing}"
[[ "$root_dv_source_name" == "$IMAGE_DATASOURCE" ]] || fail "root DataVolume sourceRef.name is ${root_dv_source_name:-missing}, expected $IMAGE_DATASOURCE"
[[ "$root_dv_source_namespace" == "vm-images" ]] || fail "root DataVolume sourceRef.namespace is ${root_dv_source_namespace:-missing}"
[[ "$root_dv_storage_class" == "ceph-block" ]] || fail "root DataVolume storageClassName is ${root_dv_storage_class:-missing}"
[[ "$root_dv_volume_mode" == "Filesystem" ]] || fail "root DataVolume volumeMode is ${root_dv_volume_mode:-missing}"
[[ "$root_pvc_storage_class" == "ceph-block" ]] || fail "root PVC storageClassName is ${root_pvc_storage_class:-missing}"
[[ "$root_pvc_volume_mode" == "Filesystem" ]] || fail "root PVC volumeMode is ${root_pvc_volume_mode:-missing}"
pass "root disk clones ${IMAGE_DATASOURCE} onto ceph-block Filesystem PVC"

section "Verify SSH"
wait_for_ssh
ssh_remote "cloud-init status --wait >/dev/null 2>&1 || true; printf 'computeinstance-smoke-ok %s\n' \"\$(hostname)\""
pass "SSH verified via LoadBalancer IP $lan_ip"

if [[ "$LIFECYCLE_CHECK" == "true" ]]; then
	section "Verify lifecycle helper"
	COMPUTEINSTANCE_LIFECYCLE_NAMESPACE="$NAMESPACE" \
		COMPUTEINSTANCE_LIFECYCLE_NAME="$VM_NAME" \
		COMPUTEINSTANCE_LIFECYCLE_ACTION=stop \
		COMPUTEINSTANCE_LIFECYCLE_SSH_CHECK=false \
		home-server/scripts/ops/computeinstance-lifecycle.sh
	COMPUTEINSTANCE_LIFECYCLE_NAMESPACE="$NAMESPACE" \
		COMPUTEINSTANCE_LIFECYCLE_NAME="$VM_NAME" \
		COMPUTEINSTANCE_LIFECYCLE_ACTION=start \
		COMPUTEINSTANCE_LIFECYCLE_SSH_KEY="$tmpdir/id_ed25519" \
		home-server/scripts/ops/computeinstance-lifecycle.sh
	COMPUTEINSTANCE_LIFECYCLE_NAMESPACE="$NAMESPACE" \
		COMPUTEINSTANCE_LIFECYCLE_NAME="$VM_NAME" \
		COMPUTEINSTANCE_LIFECYCLE_ACTION=planned-restart \
		COMPUTEINSTANCE_LIFECYCLE_SSH_KEY="$tmpdir/id_ed25519" \
		home-server/scripts/ops/computeinstance-lifecycle.sh
	pass "lifecycle stop, start, and planned restart verified"

	if [[ -n "$LIFECYCLE_RESIZE_SIZE" ]]; then
		COMPUTEINSTANCE_LIFECYCLE_NAMESPACE="$NAMESPACE" \
			COMPUTEINSTANCE_LIFECYCLE_NAME="$VM_NAME" \
			COMPUTEINSTANCE_LIFECYCLE_ACTION=resize \
			COMPUTEINSTANCE_LIFECYCLE_SIZE="$LIFECYCLE_RESIZE_SIZE" \
			COMPUTEINSTANCE_LIFECYCLE_SSH_KEY="$tmpdir/id_ed25519" \
			home-server/scripts/ops/computeinstance-lifecycle.sh
		resized_size="$(
			kubectl -n "$NAMESPACE" get "computeinstance/$VM_NAME" \
				-o jsonpath='{.spec.size}'
		)"
		[[ "$resized_size" == "$LIFECYCLE_RESIZE_SIZE" ]] || fail "ComputeInstance size is $resized_size, expected $LIFECYCLE_RESIZE_SIZE"
		pass "lifecycle stopped resize to $LIFECYCLE_RESIZE_SIZE verified"
	fi
fi

section "Delete ComputeInstance"
kubectl -n "$NAMESPACE" delete "computeinstance/$VM_NAME" --wait=false

if ! wait_for_absent "computeinstance/$VM_NAME" "$DELETE_TIMEOUT_SECONDS"; then
	fail "computeinstance/$VM_NAME was not deleted"
fi
if ! wait_for_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" "$DELETE_TIMEOUT_SECONDS"; then
	fail "Crossplane Object ${VM_NAME}-cloudinit was not deleted"
fi
if ! wait_for_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-root-datavolume" "$DELETE_TIMEOUT_SECONDS"; then
	fail "Crossplane Object ${VM_NAME}-root-datavolume was not deleted"
fi
if ! wait_for_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh" "$DELETE_TIMEOUT_SECONDS"; then
	fail "Crossplane Object ${VM_NAME}-ssh was not deleted"
fi
if ! wait_for_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm" "$DELETE_TIMEOUT_SECONDS"; then
	fail "Crossplane Object ${VM_NAME}-vm was not deleted"
fi
if ! wait_for_absent "secret/${VM_NAME}-cloudinit" "$DELETE_TIMEOUT_SECONDS"; then
	fail "generated Secret/${VM_NAME}-cloudinit was not deleted"
fi
if ! wait_for_absent "svc/${VM_NAME}-ssh" "$DELETE_TIMEOUT_SECONDS"; then
	fail "generated Service/${VM_NAME}-ssh was not deleted"
fi
if ! wait_for_absent "vm/$VM_NAME" "$DELETE_TIMEOUT_SECONDS"; then
	fail "generated VirtualMachine/$VM_NAME was not deleted"
fi
if ! wait_for_absent "vmi/$VM_NAME" "$DELETE_TIMEOUT_SECONDS"; then
	fail "VirtualMachineInstance/$VM_NAME was not deleted"
fi
if [[ "$DELETION_POLICY" == "Delete" ]]; then
	if ! wait_for_absent "datavolume/${VM_NAME}-root" "$DELETE_TIMEOUT_SECONDS"; then
		fail "DataVolume/${VM_NAME}-root was not deleted"
	fi
	if ! wait_for_absent "pvc/${VM_NAME}-root" "$DELETE_TIMEOUT_SECONDS"; then
		fail "PVC/${VM_NAME}-root was not deleted"
	fi
	pass "generated VM resources and root PVC were deleted"
else
	kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" >/dev/null
	kubectl -n "$NAMESPACE" get "pvc/${VM_NAME}-root" >/dev/null
	pass "generated root DataVolume and PVC were retained"

	kubectl -n "$NAMESPACE" delete "datavolume/${VM_NAME}-root" --wait=false
	if ! wait_for_absent "datavolume/${VM_NAME}-root" "$DELETE_TIMEOUT_SECONDS"; then
		fail "retained DataVolume/${VM_NAME}-root was not deleted during cleanup"
	fi
	if ! wait_for_absent "pvc/${VM_NAME}-root" "$DELETE_TIMEOUT_SECONDS"; then
		fail "retained PVC/${VM_NAME}-root was not deleted during cleanup"
	fi
	pass "retained root DataVolume and PVC cleanup completed"
fi

section "Delete input SSH key Secret"
kubectl -n "$NAMESPACE" delete "secret/$SECRET_NAME" --ignore-not-found
if ! wait_for_absent "secret/$SECRET_NAME" 120; then
	fail "input Secret/$SECRET_NAME was not deleted"
fi

cleanup_done="true"
rm -rf "$tmpdir"
tmpdir=""

section "PVC policy"
pass "Disposable ComputeInstance root PVC policy is $DELETION_POLICY"
