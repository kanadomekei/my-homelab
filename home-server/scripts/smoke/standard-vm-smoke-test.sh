#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
NAMESPACE="${STANDARD_VM_SMOKE_NAMESPACE:-standard-vm-smoke}"
VM_NAME="${STANDARD_VM_SMOKE_VM_NAME:-debian-12-smoke}"
IMPORT_TIMEOUT="${STANDARD_VM_IMPORT_TIMEOUT:-30m}"
VM_TIMEOUT="${STANDARD_VM_BOOT_TIMEOUT:-10m}"
KEEP_NAMESPACE="${STANDARD_VM_SMOKE_KEEP_NAMESPACE:-false}"

tmpdir=""

section() {
	printf '\n== %s ==\n' "$1"
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		printf '[FAIL] %s is required\n' "$1" >&2
		exit 2
	fi
}

wait_for_service_endpoint() {
	local endpoint_ips

	for _ in $(seq 1 60); do
		endpoint_ips="$(
			kubectl -n "$NAMESPACE" get "endpoints/${VM_NAME}-ssh" \
				-o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null || true
		)"
		if [[ -n "$endpoint_ips" ]]; then
			return 0
		fi
		sleep 2
	done

	printf '[FAIL] service/%s-ssh has no ready endpoints\n' "$VM_NAME" >&2
	kubectl -n "$NAMESPACE" get svc,endpoints,pod -o wide
	return 1
}

cleanup() {
	if [[ -n "$tmpdir" ]]; then
		rm -rf "$tmpdir"
	fi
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

	printf '[FAIL] vmi/%s was not created\n' "$VM_NAME" >&2
	return 1
}

wait_for_root_datavolume_object() {
	for _ in $(seq 1 60); do
		if kubectl -n "$NAMESPACE" get "datavolume/${VM_NAME}-root" >/dev/null 2>&1; then
			return 0
		fi
		sleep 2
	done

	printf '[FAIL] datavolume/%s-root was not created\n' "$VM_NAME" >&2
	return 1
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

nodeport_remote() {
	local node_name
	local node_ip
	local node_port

	node_name="$(kubectl -n "$NAMESPACE" get "vmi/$VM_NAME" -o jsonpath='{.status.nodeName}')"
	node_ip="$(kubectl get "node/$node_name" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')"
	node_port="$(kubectl -n "$NAMESPACE" get "svc/${VM_NAME}-ssh-nodeport" -o jsonpath='{.spec.ports[0].nodePort}')"

	ssh \
		-i "$tmpdir/id_ed25519" \
		-p "$node_port" \
		-o BatchMode=yes \
		-o ConnectTimeout=5 \
		-o IdentitiesOnly=yes \
		-o StrictHostKeyChecking=no \
		-o UserKnownHostsFile=/dev/null \
		"validator@$node_ip" \
		"$@"
}

wait_for_ssh() {
	for _ in $(seq 1 90); do
		if ssh_remote true >/dev/null 2>&1; then
			return 0
		fi
		sleep 5
	done

	printf '[FAIL] SSH did not become ready\n' >&2
	kubectl -n "$NAMESPACE" get vm,vmi,pod,svc,endpoints
	return 1
}

wait_for_nodeport_ssh() {
	for _ in $(seq 1 60); do
		if nodeport_remote true >/dev/null 2>&1; then
			return 0
		fi
		sleep 5
	done

	printf '[FAIL] NodePort SSH did not become ready\n' >&2
	kubectl -n "$NAMESPACE" get vm,vmi,pod,svc,endpoints -o wide
	return 1
}

trap cleanup EXIT

cd "$ROOT_DIR"

require_command kubectl
require_command virtctl
require_command ssh
require_command ssh-keygen

tmpdir="$(mktemp -d)"

section "Generate temporary SSH key"
ssh-keygen -t ed25519 -N "" -f "$tmpdir/id_ed25519" -C standard-vm-smoke >/dev/null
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

section "Create smoke VM"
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
    app.kubernetes.io/part-of: standard-vm-smoke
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
apiVersion: v1
kind: Service
metadata:
  name: ${VM_NAME}-ssh-nodeport
  labels:
    app.kubernetes.io/name: ${VM_NAME}
    app.kubernetes.io/part-of: standard-vm-smoke
spec:
  type: NodePort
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
    app.kubernetes.io/part-of: standard-vm-smoke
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
        app.kubernetes.io/part-of: standard-vm-smoke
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
              macAddress: "02:00:00:00:12:34"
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

section "Boot and verify SSH"
start_vm
wait_for_service_endpoint
wait_for_ssh
ssh_remote "cloud-init status --wait >/dev/null 2>&1 || true; test -f /etc/debian_version; sudo sh -c 'echo standard-vm-smoke > /var/tmp/standard-vm-smoke'"
printf '[PASS] SSH reached the VM and Debian root disk is writable\n'
wait_for_nodeport_ssh
nodeport_remote "test -f /etc/debian_version"
printf '[PASS] NodePort SSH reached the VM through a node LAN address\n'

section "Stop, start, and verify disk persistence"
virtctl -n "$NAMESPACE" stop "$VM_NAME"
kubectl -n "$NAMESPACE" wait "vmi/$VM_NAME" --for=delete --timeout=5m
start_vm
wait_for_service_endpoint
wait_for_ssh
ssh_remote "test \"\$(cat /var/tmp/standard-vm-smoke)\" = standard-vm-smoke"
wait_for_nodeport_ssh
nodeport_remote "test \"\$(cat /var/tmp/standard-vm-smoke)\" = standard-vm-smoke"
printf '[PASS] VM restarted and root disk data persisted\n'

section "Delete smoke VM namespace"
kubectl delete namespace "$NAMESPACE" --wait=true
kubectl -n vm-images delete rolebinding "${NAMESPACE}-cloner" --ignore-not-found >/dev/null
KEEP_NAMESPACE=true

printf '\n[PASS] Standard VM smoke test completed\n'
