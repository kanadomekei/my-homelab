#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NAMESPACE="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_NAMESPACE:-vm-workloads}"
VM_NAME="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_NAME:-debian-12-existing-root-test}"
ROOT_PVC="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_ROOT_PVC:-${VM_NAME}-root}"
SECRET_NAME="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_SECRET_NAME:-${VM_NAME}-ssh-public-key}"
USERNAME="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_USERNAME:-validator}"
IMAGE="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_IMAGE:-debian-12}"
SIZE="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_SIZE:-small}"
ROOT_SIZE="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_ROOT_SIZE:-16Gi}"
INSTANCE_TIMEOUT="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_INSTANCE_TIMEOUT:-20m}"
VM_TIMEOUT="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_VM_TIMEOUT:-15m}"
DELETE_TIMEOUT_SECONDS="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_DELETE_TIMEOUT_SECONDS:-600}"
SSH_TIMEOUT_SECONDS="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_SSH_TIMEOUT_SECONDS:-600}"
KEEP_ON_FAILURE="${COMPUTEINSTANCE_EXISTING_PVC_SMOKE_KEEP_ON_FAILURE:-false}"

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
	kubectl -n "$NAMESPACE" delete "datavolume/$ROOT_PVC" --ignore-not-found --wait=false >/dev/null 2>&1 || true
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

if [[ "$VM_NAME" == "debian-12-lan" || "$ROOT_PVC" == "debian-12-lan-root" ]]; then
	fail "refusing to use persistent debian-12-lan VM or root PVC names"
fi

section "Preflight"
kubectl get namespace "$NAMESPACE" >/dev/null
kubectl get xrd computeinstances.platform.kanadome.com >/dev/null
kubectl get composition standard-computeinstance >/dev/null
kubectl -n vm-images get datasource debian-12-genericcloud-amd64 >/dev/null

ensure_absent "computeinstance/$VM_NAME"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit"
ensure_absent "objects.kubernetes.m.crossplane.io/${ROOT_PVC}-datavolume"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh"
ensure_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm"
ensure_absent "secret/$SECRET_NAME"
ensure_absent "secret/${VM_NAME}-cloudinit"
ensure_absent "svc/${VM_NAME}-ssh"
ensure_absent "vm/$VM_NAME"
ensure_absent "vmi/$VM_NAME"
ensure_absent "datavolume/$ROOT_PVC"
ensure_absent "pvc/$ROOT_PVC"
pass "smoke resource names are available"

tmpdir="$(mktemp -d)"

section "Generate temporary SSH key"
ssh-keygen -t ed25519 -N "" -f "$tmpdir/id_ed25519" -C "computeinstance-existing-pvc-smoke-${VM_NAME}" >/dev/null
public_key="$(<"$tmpdir/id_ed25519.pub")"
pass "temporary key generated"

section "Create existing root PVC source"
kubectl -n "$NAMESPACE" apply -f - <<EOF
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  name: ${ROOT_PVC}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: computeinstance-existing-root-pvc-smoke-test
spec:
  sourceRef:
    kind: DataSource
    name: debian-12-genericcloud-amd64
    namespace: vm-images
  storage:
    storageClassName: ceph-block
    accessModes:
      - ReadWriteOnce
    volumeMode: Filesystem
    resources:
      requests:
        storage: ${ROOT_SIZE}
EOF
created_resources="true"

wait_for_resource "pvc/$ROOT_PVC" 180
pass "existing root PVC request is created"

section "Create disposable ComputeInstance with existingRootPVC"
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
    app.kubernetes.io/part-of: computeinstance-existing-root-pvc-smoke-test
spec:
  image: ${IMAGE}
  size: ${SIZE}
  storage:
    existingRootPVC: ${ROOT_PVC}
  access:
    ssh:
      username: ${USERNAME}
      publicKeySecretRef:
        name: ${SECRET_NAME}
    lan:
      enabled: true
      ipMode: Auto
  power: Running
EOF

section "Wait for Crossplane generated resources"
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" 180
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-vm" 180
wait_for_resource "objects.kubernetes.m.crossplane.io/${VM_NAME}-ssh" 180

section "Wait for existing root PVC population"
kubectl -n "$NAMESPACE" wait "datavolume/$ROOT_PVC" \
	--for=jsonpath='{.status.phase}'=Succeeded \
	--timeout="$VM_TIMEOUT"
kubectl -n "$NAMESPACE" wait "pvc/$ROOT_PVC" \
	--for=jsonpath='{.status.phase}'=Bound \
	--timeout="$VM_TIMEOUT"
pass "existing root PVC source is populated and bound"

kubectl -n "$NAMESPACE" wait "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" \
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

[[ "$status_root_pvc" == "$ROOT_PVC" ]] || fail "status.rootPVC is ${status_root_pvc:-missing}"
[[ "$status_disk_policy" == "Retain" ]] || fail "status.diskDeletionPolicy is ${status_disk_policy:-missing}, expected Retain"
[[ "$status_root_disk_source" == "ExistingPVC" ]] || fail "status.rootDiskSource is ${status_root_disk_source:-missing}, expected ExistingPVC"
[[ "$status_root_disk_managed" == "false" ]] || fail "status.rootDiskManaged is ${status_root_disk_managed:-missing}, expected false"
[[ "$status_root_disk_retained" == "true" ]] || fail "status.rootDiskRetainedOnDelete is ${status_root_disk_retained:-missing}, expected true"
[[ "$status_vm_ready" == "true" ]] || fail "status.vmReady is ${status_vm_ready:-missing}"
[[ "$status_ssh_ready" == "true" ]] || fail "status.sshReady is ${status_ssh_ready:-missing}"
[[ "$status_restart_required" == "false" ]] || fail "status.restartRequired is ${status_restart_required:-missing}"
if kubectl -n "$NAMESPACE" get "objects.kubernetes.m.crossplane.io/${ROOT_PVC}-datavolume" >/dev/null 2>&1; then
	fail "existingRootPVC path should not create Crossplane root DataVolume Object"
fi
pass "ComputeInstance status exposes retained existing root PVC state"

section "Wait for VM runtime"
wait_for_resource "vmi/$VM_NAME" 180
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
	--for=jsonpath='{.status.phase}'=Running \
	--timeout="$VM_TIMEOUT"
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
	--for=condition=Ready \
	--timeout="$VM_TIMEOUT"
wait_for_lb_ip 300
pass "VM is Running and Ready with SSH IP $lan_ip"

section "Verify SSH"
wait_for_ssh
ssh_remote "cloud-init status --wait >/dev/null 2>&1 || true; printf 'computeinstance-existing-root-pvc-smoke-ok %s\n' \"\$(hostname)\""
pass "SSH verified via LoadBalancer IP $lan_ip"

section "Delete ComputeInstance"
kubectl -n "$NAMESPACE" delete "computeinstance/$VM_NAME" --wait=false

if ! wait_for_absent "computeinstance/$VM_NAME" "$DELETE_TIMEOUT_SECONDS"; then
	fail "computeinstance/$VM_NAME was not deleted"
fi
if ! wait_for_absent "objects.kubernetes.m.crossplane.io/${VM_NAME}-cloudinit" "$DELETE_TIMEOUT_SECONDS"; then
	fail "Crossplane Object ${VM_NAME}-cloudinit was not deleted"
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
pass "generated VM resources were deleted"

section "Verify retained existing root PVC"
kubectl -n "$NAMESPACE" get "datavolume/$ROOT_PVC" >/dev/null
kubectl -n "$NAMESPACE" get "pvc/$ROOT_PVC" >/dev/null
pass "existing root DataVolume and PVC were retained after ComputeInstance deletion"

section "Cleanup retained test resources"
kubectl -n "$NAMESPACE" delete "secret/$SECRET_NAME" --ignore-not-found
kubectl -n "$NAMESPACE" delete "datavolume/$ROOT_PVC" --wait=false

if ! wait_for_absent "secret/$SECRET_NAME" 120; then
	fail "input Secret/$SECRET_NAME was not deleted"
fi
if ! wait_for_absent "datavolume/$ROOT_PVC" "$DELETE_TIMEOUT_SECONDS"; then
	fail "DataVolume/$ROOT_PVC was not deleted"
fi
if ! wait_for_absent "pvc/$ROOT_PVC" "$DELETE_TIMEOUT_SECONDS"; then
	fail "PVC/$ROOT_PVC was not deleted"
fi
pass "retained test root PVC cleanup completed"

cleanup_done="true"
rm -rf "$tmpdir"
tmpdir=""

section "PVC policy"
pass "existingRootPVC is retained on ComputeInstance deletion"
