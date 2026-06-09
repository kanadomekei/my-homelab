#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NAMESPACE="${CILIUM_L2_SMOKE_NAMESPACE:-cilium-l2-vm-smoke}"
VM_NAME="${CILIUM_L2_SMOKE_VM_NAME:-debian-12-l2-smoke}"
SERVICE_NAME="${CILIUM_L2_SMOKE_SERVICE_NAME:-${VM_NAME}-ssh-lb}"
IMPORT_TIMEOUT="${STANDARD_VM_IMPORT_TIMEOUT:-30m}"
VM_TIMEOUT="${STANDARD_VM_BOOT_TIMEOUT:-10m}"
KEEP_NAMESPACE="${CILIUM_L2_SMOKE_KEEP_NAMESPACE:-false}"
CANARY_IP="${CILIUM_L2_CANARY_IP:-}"

tmpdir=""

section() {
	printf '\n== %s ==\n' "$1"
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

cleanup() {
	if [[ -n "$tmpdir" ]]; then
		rm -rf "$tmpdir"
	fi

	CILIUM_L2_CANARY_NAMESPACE="$NAMESPACE" \
		CILIUM_L2_CANARY_VM_NAME="$VM_NAME" \
		CILIUM_L2_CANARY_SERVICE_NAME="$SERVICE_NAME" \
		CILIUM_L2_CANARY_IP="$CANARY_IP" \
		home-server/scripts/smoke/cilium-l2-vm-canary.sh delete >/dev/null 2>&1 || true

	if [[ "$KEEP_NAMESPACE" != "true" ]]; then
		kubectl -n vm-images delete rolebinding "${NAMESPACE}-cloner" \
			--ignore-not-found >/dev/null 2>&1 || true
		kubectl delete namespace "$NAMESPACE" --ignore-not-found --wait=true >/dev/null
	fi
}

wait_for_vmi_object() {
	for _ in $(seq 1 60); do
		if kubectl -n "$NAMESPACE" get "vmi/$VM_NAME" >/dev/null 2>&1; then
			return 0
		fi
		sleep 2
	done

	fail "vmi/$VM_NAME was not created"
}

wait_for_root_datavolume_object() {
	for _ in $(seq 1 60); do
		if kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" >/dev/null 2>&1; then
			return 0
		fi
		sleep 2
	done

	fail "datavolume/$VM_NAME-root was not created"
}

start_vm() {
	virtctl -n "$NAMESPACE" start "$VM_NAME"
	wait_for_root_datavolume_object
	kubectl -n "$NAMESPACE" wait "datavolume/${VM_NAME}-root" \
		--for=condition=Ready \
		--timeout="$IMPORT_TIMEOUT"
	wait_for_vmi_object
	kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
		--for=jsonpath='{.status.phase}'=Running \
		--timeout="$VM_TIMEOUT"
	kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" \
		--for=condition=Ready \
		--timeout="$VM_TIMEOUT"
}

ssh_remote() {
	virtctl -n "$NAMESPACE" ssh "validator@vm/$VM_NAME" \
		--identity-file "$tmpdir/id_ed25519" \
		--local-ssh-opts "-o BatchMode=yes" \
		--local-ssh-opts "-o ConnectTimeout=5" \
		--local-ssh-opts "-o IdentitiesOnly=yes" \
		--local-ssh-opts "-o StrictHostKeyChecking=no" \
		--local-ssh-opts "-o UserKnownHostsFile=/dev/null" \
		--command "$*"
}

wait_for_ssh() {
	for _ in $(seq 1 90); do
		if ssh_remote true >/dev/null 2>&1; then
			return 0
		fi
		sleep 5
	done

	kubectl -n "$NAMESPACE" get vm,vmi,pod,svc,endpoints -o wide >&2
	fail "virtctl SSH did not become ready"
}

trap cleanup EXIT

cd "$ROOT_DIR"

require_command kubectl
require_command virtctl
require_command ssh
require_command ssh-keygen

[[ -n "$CANARY_IP" ]] || fail "set CILIUM_L2_CANARY_IP to a reserved unused LAN address"

section "Cilium L2 preflight"
CILIUM_L2_CANARY_NAMESPACE="$NAMESPACE" \
	CILIUM_L2_CANARY_VM_NAME="$VM_NAME" \
	CILIUM_L2_CANARY_SERVICE_NAME="$SERVICE_NAME" \
	CILIUM_L2_CANARY_IP="$CANARY_IP" \
	home-server/scripts/smoke/cilium-l2-vm-canary.sh preflight

tmpdir="$(mktemp -d)"

section "Generate temporary SSH key"
ssh-keygen -t ed25519 -N "" -f "$tmpdir/id_ed25519" -C cilium-l2-vm-smoke >/dev/null
public_key="$(<"$tmpdir/id_ed25519.pub")"

cat >"$tmpdir/user-data.yaml" <<EOF
#cloud-config
users:
  - name: validator
    groups: sudo
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys:
      - $public_key
ssh_pwauth: false
disable_root: true
package_update: false
EOF

section "Apply standard VM catalog"
kubectl apply -k home-server/gitops/platform/services/compute/vm-catalog/standard
kubectl -n vm-images wait datavolume/debian-12-genericcloud-amd64 \
	--for=condition=Ready \
	--timeout="$IMPORT_TIMEOUT"

section "Create L2 smoke VM"
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n vm-images create rolebinding "${NAMESPACE}-cloner" \
	--role=standard-vm-catalog-cloner \
	--serviceaccount="${NAMESPACE}:default" \
	--dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NAMESPACE" create secret generic "${VM_NAME}-cloudinit" \
	--from-file=userdata="$tmpdir/user-data.yaml" \
	--dry-run=client -o yaml | kubectl apply -f -

kubectl -n "$NAMESPACE" apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: ${VM_NAME}-ssh
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: cilium-l2-vm-smoke
spec:
  type: ClusterIP
  selector:
    kubevirt.io/domain: ${VM_NAME}
  ports:
    - name: ssh
      port: 22
      protocol: TCP
      targetPort: 22
---
apiVersion: kubevirt.io/v1
kind: VirtualMachine
metadata:
  name: ${VM_NAME}
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: cilium-l2-vm-smoke
spec:
  runStrategy: Manual
  instancetype:
    kind: VirtualMachineClusterInstancetype
    name: vm-standard-small
  dataVolumeTemplates:
    - metadata:
        name: ${VM_NAME}-root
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
              storage: 16Gi
  template:
    metadata:
      labels:
        app.kubernetes.io/name: ${VM_NAME}
        app.kubernetes.io/part-of: cilium-l2-vm-smoke
        kubevirt.io/domain: ${VM_NAME}
    spec:
      domain:
        devices:
          disks:
            - name: rootdisk
              disk:
                bus: virtio
            - name: cloudinitdisk
              disk:
                bus: virtio
          interfaces:
            - name: default
              macAddress: "02:00:00:00:24:12"
              masquerade: {}
              ports:
                - name: ssh
                  port: 22
                  protocol: TCP
        features:
          acpi: {}
      networks:
        - name: default
          pod: {}
      volumes:
        - name: rootdisk
          dataVolume:
            name: ${VM_NAME}-root
        - name: cloudinitdisk
          cloudInitNoCloud:
            secretRef:
              name: ${VM_NAME}-cloudinit
EOF

section "Boot and verify local VM SSH"
start_vm
wait_for_ssh
ssh_remote "cloud-init status --wait >/dev/null 2>&1 || true; test -f /etc/debian_version; sudo sh -c 'echo cilium-l2-vm-smoke > /var/tmp/cilium-l2-vm-smoke'"
printf '[PASS] virtctl SSH reached the VM\n'

section "Apply and verify Cilium L2 LoadBalancer"
CILIUM_L2_CANARY_NAMESPACE="$NAMESPACE" \
	CILIUM_L2_CANARY_VM_NAME="$VM_NAME" \
	CILIUM_L2_CANARY_SERVICE_NAME="$SERVICE_NAME" \
	CILIUM_L2_CANARY_IP="$CANARY_IP" \
	CILIUM_L2_CANARY_SSH_IDENTITY="$tmpdir/id_ed25519" \
	home-server/scripts/smoke/cilium-l2-vm-canary.sh apply
CILIUM_L2_CANARY_NAMESPACE="$NAMESPACE" \
	CILIUM_L2_CANARY_VM_NAME="$VM_NAME" \
	CILIUM_L2_CANARY_SERVICE_NAME="$SERVICE_NAME" \
	CILIUM_L2_CANARY_IP="$CANARY_IP" \
	CILIUM_L2_CANARY_SSH_IDENTITY="$tmpdir/id_ed25519" \
	home-server/scripts/smoke/cilium-l2-vm-canary.sh ssh

section "Stop, start, and verify L2 SSH persistence"
virtctl -n "$NAMESPACE" stop "$VM_NAME"
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" --for=delete --timeout=5m
start_vm
wait_for_ssh
ssh_remote "test \"\$(cat /var/tmp/cilium-l2-vm-smoke)\" = cilium-l2-vm-smoke"
CILIUM_L2_CANARY_NAMESPACE="$NAMESPACE" \
	CILIUM_L2_CANARY_VM_NAME="$VM_NAME" \
	CILIUM_L2_CANARY_SERVICE_NAME="$SERVICE_NAME" \
	CILIUM_L2_CANARY_IP="$CANARY_IP" \
	CILIUM_L2_CANARY_SSH_IDENTITY="$tmpdir/id_ed25519" \
	home-server/scripts/smoke/cilium-l2-vm-canary.sh ssh
printf '[PASS] Cilium L2 VM smoke test completed\n'
