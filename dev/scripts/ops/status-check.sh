#!/usr/bin/env bash
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MODE="${1:-daily}"

export KUBECONFIG="${KUBECONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/kube/kubeconfig}"
export TALOSCONFIG="${TALOSCONFIG:-${ROOT_DIR}/.local/plain-talos-rebuild/talosconfig}"
export CLOUDFLARE_ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-cbe99eea7a3062601170e6b35dcb630d}"

failed=false

pass() {
	printf '[PASS] %s\n' "$1"
}

warn() {
	printf '[WARN] %s\n' "$1" >&2
}

fail() {
	printf '[FAIL] %s\n' "$1" >&2
	failed=true
}

require_command() {
	if ! command -v "$1" >/dev/null 2>&1; then
		fail "$1 is required"
	fi
}

section() {
	printf '\n== %s ==\n' "$1"
}

same_ready_count() {
	local value="$1"
	local ready="${value%/*}"
	local desired="${value#*/}"
	[[ "$ready" =~ ^[0-9]+$ && "$desired" =~ ^[0-9]+$ && "$desired" -gt 0 && "$ready" -eq "$desired" ]]
}

daemonset_ready() {
	local namespace="$1"
	local ds="$2"
	local desired ready

	desired="$(kubectl -n "$namespace" get ds "$ds" -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null || true)"
	ready="$(kubectl -n "$namespace" get ds "$ds" -o jsonpath='{.status.numberReady}' 2>/dev/null || true)"
	if [[ -n "$desired" && "$desired" == "$ready" ]]; then
		pass "daemonset $namespace/$ds ready $ready/$desired"
	else
		fail "daemonset $namespace/$ds ready ${ready:-missing}/${desired:-missing}"
	fi
}

cilium_config_value() {
	kubectl -n kube-system get cm cilium-config -o "jsonpath={.data.$1}" 2>/dev/null || true
}

run_capture() {
	local output
	if ! output="$("$@" 2>&1)"; then
		printf '%s\n' "$output"
		return 1
	fi
	printf '%s\n' "$output"
}

check_kubernetes() {
	section "Kubernetes"

	local not_ready
	not_ready="$(kubectl get nodes --no-headers | awk '$2 !~ /(^|,)Ready($|,)/ {print $1":"$2}')"
	if [[ -z "$not_ready" ]]; then
		pass "all nodes are Ready"
	else
		fail "not-ready nodes: $not_ready"
	fi

	local bad_pods
	bad_pods="$(
		kubectl get pods -A --no-headers \
			--field-selector=status.phase!=Running,status.phase!=Succeeded \
			2>/dev/null | awk '{print $1"/"$2":"$4}'
	)"
	if [[ -z "$bad_pods" ]]; then
		pass "no Pending/Failed/Unknown pods"
	else
		fail "non-running pods found: $bad_pods"
	fi

	daemonset_ready kube-system cilium
	daemonset_ready kube-system cilium-envoy

	local kpr l2
	kpr="$(cilium_config_value kube-proxy-replacement)"
	l2="$(cilium_config_value enable-l2-announcements)"

	if [[ "$kpr" == "true" ]]; then
		if kubectl -n kube-system get ds kube-proxy >/dev/null 2>&1; then
			fail "kube-proxy is still present while Cilium kube-proxy replacement is enabled"
		else
			pass "kube-proxy is absent because Cilium kube-proxy replacement is enabled"
		fi
	else
		daemonset_ready kube-system kube-proxy
	fi

	if [[ "$l2" == "true" && "$kpr" != "true" ]]; then
		fail "Cilium L2 announcements are enabled without kube-proxy replacement"
	fi
}

check_flux() {
	section "Flux"

	local not_ready
	not_ready="$(flux get kustomizations --status-selector ready=false 2>/dev/null | awk 'NR > 1 {print}')"
	if [[ -z "$not_ready" ]]; then
		pass "all Flux Kustomizations are Ready"
	else
		fail "Flux Kustomizations not Ready: $not_ready"
	fi

	not_ready="$(flux get helmreleases --all-namespaces --status-selector ready=false 2>/dev/null | awk 'NR > 1 {print}')"
	if [[ -z "$not_ready" ]]; then
		pass "all Flux HelmReleases are Ready"
	else
		fail "Flux HelmReleases not Ready: $not_ready"
	fi
}

check_ceph() {
	section "Rook/Ceph"

	local health
	health="$(kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status 2>/dev/null || true)"
	if grep -q 'health: HEALTH_OK' <<<"$health"; then
		pass "Ceph health is HEALTH_OK"
	else
		fail "Ceph health is not HEALTH_OK"
		printf '%s\n' "$health"
	fi
}

check_vault() {
	section "Vault"

	local pods
	pods="$(kubectl -n vault get pods --no-headers 2>/dev/null | awk '$2 != "1/1" || $3 != "Running" {print $1":"$2":"$3}')"
	if [[ -z "$pods" ]]; then
		pass "Vault pods are Running"
	else
		fail "Vault pods not healthy: $pods"
	fi

	local pod sealed
	for pod in vault-0 vault-1 vault-2; do
		sealed="$(kubectl -n vault exec "$pod" -- vault status -format=json 2>/dev/null | jq -r '.sealed' 2>/dev/null || true)"
		if [[ "$sealed" == "false" ]]; then
			pass "$pod is unsealed"
		else
			fail "$pod sealed status is ${sealed:-unknown}"
		fi
	done
}

check_velero() {
	section "Velero"

	local velero_ready node_agent_ready bsl_phase disabled_schedules
	velero_ready="$(kubectl -n velero get deploy velero -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$velero_ready"; then
		pass "Velero deployment ready $velero_ready"
	else
		fail "Velero deployment ready ${velero_ready:-missing}"
	fi

	node_agent_ready="$(kubectl -n velero get ds node-agent -o jsonpath='{.status.numberReady}/{.status.desiredNumberScheduled}' 2>/dev/null || true)"
	if same_ready_count "$node_agent_ready"; then
		pass "Velero node-agent ready $node_agent_ready"
	else
		fail "Velero node-agent ready ${node_agent_ready:-missing}"
	fi

	bsl_phase="$(kubectl -n velero get backupstoragelocation r2 -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$bsl_phase" == "Available" ]]; then
		pass "BackupStorageLocation/r2 is Available"
	else
		fail "BackupStorageLocation/r2 phase is ${bsl_phase:-missing}"
	fi

	disabled_schedules="$(kubectl -n velero get schedules -o jsonpath='{range .items[?(@.spec.paused==true)]}{.metadata.name}{"\n"}{end}' 2>/dev/null)"
	if [[ -z "$disabled_schedules" ]]; then
		pass "Velero schedules are enabled"
	else
		fail "paused Velero schedules: $disabled_schedules"
	fi

	local schedules_json
	schedules_json="$(kubectl -n velero get schedules -o json 2>/dev/null || true)"
	if [[ -z "$schedules_json" ]]; then
		fail "Velero schedules are missing or unreadable"
	else
		check_velero_schedule "$schedules_json" velero-cluster-resources-daily "0 18 * * *" 168h false
		check_velero_schedule "$schedules_json" velero-app-data-daily "30 18 * * *" 168h true
		check_velero_schedule "$schedules_json" velero-cluster-resources-weekly "0 19 * * 0" 672h false
		check_velero_schedule "$schedules_json" velero-app-data-weekly "30 19 * * 0" 672h true
		check_velero_schedule "$schedules_json" velero-cluster-resources-monthly "0 20 1 * *" 2160h false
		check_velero_schedule "$schedules_json" velero-app-data-monthly "30 20 1 * *" 2160h true
	fi

	local latest_failed
	latest_failed="$(
		kubectl -n velero get backups.velero.io \
			--sort-by=.metadata.creationTimestamp \
			-o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.phase}{"\n"}{end}' 2>/dev/null |
			tail -20 |
			awk '$2 != "Completed" {print $1":"$2}'
	)"
	if [[ -z "$latest_failed" ]]; then
		pass "latest Velero backups are Completed"
	else
		fail "latest Velero backups not Completed: $latest_failed"
	fi
}

check_velero_schedule() {
	local schedules_json="$1"
	local name="$2"
	local expected_schedule="$3"
	local expected_ttl="$4"
	local expected_fs_backup="$5"
	local schedule
	local phase
	local ttl
	local fs_backup
	local storage_location

	schedule="$(
		jq -r --arg name "$name" \
			'.items[] | select(.metadata.name == $name) | .spec.schedule // ""' \
			<<<"$schedules_json"
	)"
	phase="$(
		jq -r --arg name "$name" \
			'.items[] | select(.metadata.name == $name) | .status.phase // ""' \
			<<<"$schedules_json"
	)"
	ttl="$(
		jq -r --arg name "$name" \
			'.items[] | select(.metadata.name == $name) | .spec.template.ttl // ""' \
			<<<"$schedules_json"
	)"
	fs_backup="$(
		jq -r --arg name "$name" \
			'.items[] | select(.metadata.name == $name) | (.spec.template.defaultVolumesToFsBackup | tostring)' \
			<<<"$schedules_json"
	)"
	storage_location="$(
		jq -r --arg name "$name" \
			'.items[] | select(.metadata.name == $name) | .spec.template.storageLocation // ""' \
			<<<"$schedules_json"
	)"

	if [[ -z "$schedule" ]]; then
		fail "Velero schedule $name is missing"
		return
	fi
	if [[ "$phase" != "Enabled" ]]; then
		fail "Velero schedule $name phase is ${phase:-missing}"
	elif [[ "$schedule" != "$expected_schedule" ]]; then
		fail "Velero schedule $name cron is $schedule expected $expected_schedule"
	elif [[ "$ttl" != "$expected_ttl" ]]; then
		fail "Velero schedule $name ttl is $ttl expected $expected_ttl"
	elif [[ "$fs_backup" != "$expected_fs_backup" ]]; then
		fail "Velero schedule $name defaultVolumesToFsBackup is $fs_backup expected $expected_fs_backup"
	elif [[ "$storage_location" != "r2" ]]; then
		fail "Velero schedule $name storageLocation is ${storage_location:-missing} expected r2"
	else
		pass "Velero schedule $name is Enabled with ttl=$expected_ttl fsBackup=$expected_fs_backup"
	fi
}

check_snapshots() {
	section "CSI Snapshots"

	local available vsc
	available="$(kubectl -n kube-system get deploy snapshot-controller -o jsonpath='{.status.availableReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$available"; then
		pass "snapshot-controller available $available"
	else
		fail "snapshot-controller available ${available:-missing}"
	fi

	vsc="$(kubectl get volumesnapshotclass ceph-block -o name 2>/dev/null || true)"
	if [[ "$vsc" == "volumesnapshotclass.snapshot.storage.k8s.io/ceph-block" ]]; then
		pass "VolumeSnapshotClass/ceph-block exists"
	else
		fail "VolumeSnapshotClass/ceph-block is missing"
	fi
}

check_virtualization() {
	section "Virtualization"

	local kubevirt_phase cdi_phase runtimeclass missing_devices datasource computeinstance_phase computeinstance_root_pvc computeinstance_vm_ready computeinstance_ssh_ready computeinstance_restart_required computeinstance_disk_policy computeinstance_backup_enabled computeinstance_backup_schedule computeinstance_backup_retention vm_ready vm_phase vm_pvc vm_root_volume_pvc vm_data_volume_template vm_root_owner_refs vm_lb_ip
	kubevirt_phase="$(kubectl -n kubevirt get kubevirt kubevirt -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$kubevirt_phase" == "Deployed" ]]; then
		pass "KubeVirt is Deployed"
	else
		fail "KubeVirt phase is ${kubevirt_phase:-missing}"
	fi

	cdi_phase="$(kubectl -n cdi get cdi cdi -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$cdi_phase" == "Deployed" ]]; then
		pass "CDI is Deployed"
	else
		fail "CDI phase is ${cdi_phase:-missing}"
	fi

	runtimeclass="$(kubectl get runtimeclass kata -o name 2>/dev/null || true)"
	if [[ "$runtimeclass" == "runtimeclass.node.k8s.io/kata" ]]; then
		pass "RuntimeClass/kata exists"
	else
		fail "RuntimeClass/kata is missing"
	fi

	missing_devices="$(
		kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.allocatable.devices\.kubevirt\.io/kvm}{" "}{.status.allocatable.devices\.kubevirt\.io/tun}{" "}{.status.allocatable.devices\.kubevirt\.io/vhost-net}{"\n"}{end}' |
			awk '$2 == "" || $3 == "" || $4 == "" {print $1}'
	)"
	if [[ -z "$missing_devices" ]]; then
		pass "all nodes advertise KubeVirt kvm/tun/vhost-net devices"
	else
		fail "nodes missing KubeVirt devices: $missing_devices"
	fi

	for datasource in debian-12-genericcloud-amd64 ubuntu-24-04-noble-cloudimg-amd64 fedora-44-cloud-base-amd64 nixos-26-05-cloudinit-amd64; do
		if kubectl -n vm-images get "datasource/${datasource}" >/dev/null 2>&1; then
			pass "VM image catalog DataSource/$datasource exists"
		else
			fail "VM image catalog DataSource/$datasource is missing"
		fi
	done

	computeinstance_phase="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ -n "$computeinstance_phase" && "$computeinstance_phase" != "WaitingForSSHKeySecret" ]]; then
		pass "ComputeInstance vm-workloads/debian-12-lan phase is $computeinstance_phase"
	else
		fail "ComputeInstance vm-workloads/debian-12-lan phase is ${computeinstance_phase:-missing}"
	fi

	computeinstance_root_pvc="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.rootPVC}' 2>/dev/null || true)"
	computeinstance_vm_ready="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.vmReady}' 2>/dev/null || true)"
	computeinstance_ssh_ready="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.sshReady}' 2>/dev/null || true)"
	computeinstance_restart_required="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.restartRequired}' 2>/dev/null || true)"
	computeinstance_disk_policy="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.diskDeletionPolicy}' 2>/dev/null || true)"
	computeinstance_backup_enabled="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.backupEnabled}' 2>/dev/null || true)"
	computeinstance_backup_schedule="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.backupSchedule}' 2>/dev/null || true)"
	computeinstance_backup_retention="$(kubectl -n vm-workloads get computeinstance debian-12-lan -o jsonpath='{.status.backupRetention}' 2>/dev/null || true)"
	if [[ "$computeinstance_root_pvc" == "debian-12-lan-root" &&
		"$computeinstance_vm_ready" == "true" &&
		"$computeinstance_ssh_ready" == "true" &&
		"$computeinstance_restart_required" == "false" &&
		"$computeinstance_disk_policy" == "Retain" &&
		"$computeinstance_backup_enabled" == "true" &&
		"$computeinstance_backup_schedule" == "weekly" &&
		"$computeinstance_backup_retention" == "672h" ]]; then
		pass "ComputeInstance status exposes storage, lifecycle, and backup fields"
	else
		fail "ComputeInstance status rootPVC=${computeinstance_root_pvc:-missing} vmReady=${computeinstance_vm_ready:-missing} sshReady=${computeinstance_ssh_ready:-missing} restartRequired=${computeinstance_restart_required:-missing} diskDeletionPolicy=${computeinstance_disk_policy:-missing} backupEnabled=${computeinstance_backup_enabled:-missing} backupSchedule=${computeinstance_backup_schedule:-missing} backupRetention=${computeinstance_backup_retention:-missing}"
	fi

	vm_ready="$(kubectl -n vm-workloads get vmi debian-12-lan -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
	vm_phase="$(kubectl -n vm-workloads get vmi debian-12-lan -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$vm_phase" == "Running" && "$vm_ready" == "True" ]]; then
		pass "generated VM vm-workloads/debian-12-lan is Running and Ready"
	else
		fail "generated VM vm-workloads/debian-12-lan phase=${vm_phase:-missing} ready=${vm_ready:-missing}"
	fi

	vm_pvc="$(kubectl -n vm-workloads get pvc debian-12-lan-root -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$vm_pvc" == "Bound" ]]; then
		pass "VM root PVC debian-12-lan-root is Bound"
	else
		fail "VM root PVC debian-12-lan-root phase is ${vm_pvc:-missing}"
	fi

	vm_root_volume_pvc="$(kubectl -n vm-workloads get vm debian-12-lan -o jsonpath='{.spec.template.spec.volumes[?(@.name=="rootdisk")].persistentVolumeClaim.claimName}' 2>/dev/null || true)"
	if [[ "$vm_root_volume_pvc" == "debian-12-lan-root" ]]; then
		pass "VM rootdisk uses existing PVC debian-12-lan-root"
	else
		fail "VM rootdisk PVC is ${vm_root_volume_pvc:-missing}"
	fi

	vm_data_volume_template="$(kubectl -n vm-workloads get vm debian-12-lan -o jsonpath='{.spec.dataVolumeTemplates[0].metadata.name}' 2>/dev/null || true)"
	if [[ -z "$vm_data_volume_template" ]]; then
		pass "VM rootdisk has no dataVolumeTemplates"
	else
		fail "VM still has dataVolumeTemplates entry ${vm_data_volume_template}"
	fi

	if kubectl -n vm-workloads get datavolume debian-12-lan-root >/dev/null 2>&1; then
		fail "legacy DataVolume/debian-12-lan-root still exists"
	else
		pass "legacy DataVolume/debian-12-lan-root is absent"
	fi

	vm_root_owner_refs="$(kubectl -n vm-workloads get pvc debian-12-lan-root -o jsonpath='{range .metadata.ownerReferences[*]}{.kind}/{.name}{" "}{end}' 2>/dev/null || true)"
	if [[ -z "$vm_root_owner_refs" ]]; then
		pass "VM root PVC has no ownerReferences"
	else
		fail "VM root PVC still has ownerReferences: $vm_root_owner_refs"
	fi

	vm_lb_ip="$(kubectl -n vm-workloads get svc debian-12-lan-ssh -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
	if [[ "$vm_lb_ip" =~ ^192\.168\.11\.24[0-9]$ ]]; then
		pass "VM SSH LoadBalancer IP is $vm_lb_ip in vm-lan pool"
	else
		fail "VM SSH LoadBalancer IP is ${vm_lb_ip:-missing}, expected 192.168.11.240-249"
	fi
}

check_platform_api() {
	section "Platform API"

	local crossplane_ready rbac_ready provider_kubernetes_healthy function_go_templating_healthy function_auto_ready_healthy computeinstance_xrd_established cnpg_ready smoke_cluster_ready smoke_pvc crossview_ready crossview_db_ready crossview_pvc loft_ready loft_pvc dev_vcluster_ready dev_vcluster_pvc cert_manager_ready cert_manager_webhook_ready cert_manager_cainjector_ready kratix_ready
	crossplane_ready="$(kubectl -n crossplane-system get deploy crossplane -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$crossplane_ready"; then
		pass "Crossplane deployment ready $crossplane_ready"
	else
		fail "Crossplane deployment ready ${crossplane_ready:-missing}"
	fi

	rbac_ready="$(kubectl -n crossplane-system get deploy crossplane-rbac-manager -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$rbac_ready"; then
		pass "Crossplane RBAC Manager deployment ready $rbac_ready"
	else
		fail "Crossplane RBAC Manager deployment ready ${rbac_ready:-missing}"
	fi

	provider_kubernetes_healthy="$(kubectl get provider.pkg.crossplane.io provider-kubernetes -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)"
	if [[ "$provider_kubernetes_healthy" == "True" ]]; then
		pass "Crossplane provider-kubernetes is Healthy"
	else
		fail "Crossplane provider-kubernetes Healthy condition is ${provider_kubernetes_healthy:-missing}"
	fi

	function_go_templating_healthy="$(kubectl get function.pkg.crossplane.io function-go-templating -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)"
	if [[ "$function_go_templating_healthy" == "True" ]]; then
		pass "Crossplane function-go-templating is Healthy"
	else
		fail "Crossplane function-go-templating Healthy condition is ${function_go_templating_healthy:-missing}"
	fi

	function_auto_ready_healthy="$(kubectl get function.pkg.crossplane.io function-auto-ready -o jsonpath='{.status.conditions[?(@.type=="Healthy")].status}' 2>/dev/null || true)"
	if [[ "$function_auto_ready_healthy" == "True" ]]; then
		pass "Crossplane function-auto-ready is Healthy"
	else
		fail "Crossplane function-auto-ready Healthy condition is ${function_auto_ready_healthy:-missing}"
	fi

	if kubectl get clusterproviderconfig.kubernetes.m.crossplane.io in-cluster >/dev/null 2>&1; then
		pass "provider-kubernetes ClusterProviderConfig/in-cluster exists"
	else
		fail "provider-kubernetes ClusterProviderConfig/in-cluster is missing"
	fi

	computeinstance_xrd_established="$(kubectl get xrd computeinstances.platform.kanadome.com -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null || true)"
	if [[ "$computeinstance_xrd_established" == "True" ]]; then
		pass "ComputeInstance XRD is Established"
	else
		fail "ComputeInstance XRD Established condition is ${computeinstance_xrd_established:-missing}"
	fi

	if kubectl get composition.apiextensions.crossplane.io standard-computeinstance >/dev/null 2>&1; then
		pass "Composition/standard-computeinstance exists"
	else
		fail "Composition/standard-computeinstance is missing"
	fi

	cnpg_ready="$(kubectl -n cnpg-system get deploy cnpg-cloudnative-pg -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$cnpg_ready"; then
		pass "CloudNativePG deployment ready $cnpg_ready"
	else
		fail "CloudNativePG deployment ready ${cnpg_ready:-missing}"
	fi

	smoke_cluster_ready="$(kubectl -n postgres-smoke get clusters.postgresql.cnpg.io smoke-pg -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
	if [[ "$smoke_cluster_ready" == "True" ]]; then
		pass "CloudNativePG smoke cluster is Ready"
	else
		fail "CloudNativePG smoke cluster Ready condition is ${smoke_cluster_ready:-missing}"
	fi

	smoke_pvc="$(kubectl -n postgres-smoke get pvc smoke-pg-1 -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$smoke_pvc" == "Bound" ]]; then
		pass "CloudNativePG smoke cluster PVC is Bound"
	else
		fail "CloudNativePG smoke cluster PVC phase is ${smoke_pvc:-missing}"
	fi

	crossview_ready="$(kubectl -n crossview get deploy crossview -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$crossview_ready"; then
		pass "Crossview deployment ready $crossview_ready"
	else
		fail "Crossview deployment ready ${crossview_ready:-missing}"
	fi

	crossview_db_ready="$(kubectl -n crossview get deploy crossview-postgres -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$crossview_db_ready"; then
		pass "Crossview PostgreSQL deployment ready $crossview_db_ready"
	else
		fail "Crossview PostgreSQL deployment ready ${crossview_db_ready:-missing}"
	fi

	crossview_pvc="$(kubectl -n crossview get pvc crossview-postgres-pvc -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$crossview_pvc" == "Bound" ]]; then
		pass "Crossview PostgreSQL PVC is Bound"
	else
		fail "Crossview PostgreSQL PVC phase is ${crossview_pvc:-missing}"
	fi

	loft_ready="$(kubectl -n vcluster-platform get deploy loft -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$loft_ready"; then
		pass "vCluster Platform deployment ready $loft_ready"
	else
		fail "vCluster Platform deployment ready ${loft_ready:-missing}"
	fi

	loft_pvc="$(kubectl -n vcluster-platform get pvc loft-audit -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$loft_pvc" == "Bound" ]]; then
		pass "vCluster Platform audit PVC is Bound"
	else
		fail "vCluster Platform audit PVC phase is ${loft_pvc:-missing}"
	fi

	dev_vcluster_ready="$(kubectl -n vcluster-dev get statefulset dev-vcluster -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$dev_vcluster_ready"; then
		pass "development vCluster StatefulSet ready $dev_vcluster_ready"
	else
		fail "development vCluster StatefulSet ready ${dev_vcluster_ready:-missing}"
	fi

	dev_vcluster_pvc="$(kubectl -n vcluster-dev get pvc data-dev-vcluster-0 -o jsonpath='{.status.phase}' 2>/dev/null || true)"
	if [[ "$dev_vcluster_pvc" == "Bound" ]]; then
		pass "development vCluster PVC is Bound"
	else
		fail "development vCluster PVC phase is ${dev_vcluster_pvc:-missing}"
	fi

	cert_manager_ready="$(kubectl -n cert-manager get deploy cert-manager -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$cert_manager_ready"; then
		pass "cert-manager deployment ready $cert_manager_ready"
	else
		fail "cert-manager deployment ready ${cert_manager_ready:-missing}"
	fi

	cert_manager_webhook_ready="$(kubectl -n cert-manager get deploy cert-manager-webhook -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$cert_manager_webhook_ready"; then
		pass "cert-manager webhook deployment ready $cert_manager_webhook_ready"
	else
		fail "cert-manager webhook deployment ready ${cert_manager_webhook_ready:-missing}"
	fi

	cert_manager_cainjector_ready="$(kubectl -n cert-manager get deploy cert-manager-cainjector -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$cert_manager_cainjector_ready"; then
		pass "cert-manager cainjector deployment ready $cert_manager_cainjector_ready"
	else
		fail "cert-manager cainjector deployment ready ${cert_manager_cainjector_ready:-missing}"
	fi

	kratix_ready="$(kubectl -n kratix-platform-system get deploy kratix-platform-controller-manager -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$kratix_ready"; then
		pass "Kratix platform controller deployment ready $kratix_ready"
	else
		fail "Kratix platform controller deployment ready ${kratix_ready:-missing}"
	fi

	if kubectl api-resources --api-group=pkg.crossplane.io 2>/dev/null | awk 'NR > 1 {found=1} END {exit !found}'; then
		pass "Crossplane package API resources are registered"
	else
		fail "Crossplane package API resources are missing"
	fi

	if kubectl api-resources --api-group=kubernetes.m.crossplane.io 2>/dev/null | awk 'NR > 1 {found=1} END {exit !found}'; then
		pass "provider-kubernetes namespaced API resources are registered"
	else
		fail "provider-kubernetes namespaced API resources are missing"
	fi

	if kubectl api-resources --api-group=platform.kanadome.com 2>/dev/null | awk '$1 == "computeinstances" {found=1} END {exit !found}'; then
		pass "ComputeInstance platform API resource is registered"
	else
		fail "ComputeInstance platform API resource is missing"
	fi

	if kubectl api-resources --api-group=postgresql.cnpg.io 2>/dev/null | awk 'NR > 1 {found=1} END {exit !found}'; then
		pass "CloudNativePG PostgreSQL API resources are registered"
	else
		fail "CloudNativePG PostgreSQL API resources are missing"
	fi

	if kubectl api-resources --api-group=platform.kratix.io 2>/dev/null | awk 'NR > 1 {found=1} END {exit !found}'; then
		pass "Kratix platform API resources are registered"
	else
		fail "Kratix platform API resources are missing"
	fi

	local litellm_ready litellm_db_ready
	litellm_ready="$(kubectl -n ai-system get deploy litellm -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$litellm_ready"; then
		pass "LiteLLM Proxy deployment ready $litellm_ready"
	else
		fail "LiteLLM Proxy deployment ready ${litellm_ready:-missing}"
	fi

	litellm_db_ready="$(kubectl -n ai-system get statefulset litellm-postgres -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$litellm_db_ready"; then
		pass "LiteLLM PostgreSQL StatefulSet ready $litellm_db_ready"
	else
		fail "LiteLLM PostgreSQL StatefulSet ready ${litellm_db_ready:-missing}"
	fi

	local open_webui_ready
	open_webui_ready="$(kubectl -n open-webui get deploy open-webui -o jsonpath='{.status.readyReplicas}/{.status.replicas}' 2>/dev/null || true)"
	if same_ready_count "$open_webui_ready"; then
		pass "Open WebUI deployment ready $open_webui_ready"
	else
		fail "Open WebUI deployment ready ${open_webui_ready:-missing}"
	fi
}

check_public_endpoints() {
	section "Public endpoints"

	local url code
	for url in \
		https://kite.kanadome.com \
		https://hubble.kanadome.com \
		https://ceph.kanadome.com \
		https://flux.kanadome.com \
		https://prometheus.kanadome.com \
		https://grafana.kanadome.com \
		https://crossview.kanadome.com \
		https://vcluster.kanadome.com \
		https://kubevirt-manager.kanadome.com \
		https://llm.kanadome.com \
		https://chat.kanadome.com \
		https://llama.kanadome.com; do
		code="$(
			curl -k -sS \
				--retry 3 \
				--retry-delay 2 \
				--connect-timeout 8 \
				-o /dev/null \
				-w '%{http_code}' \
				"$url" || true
		)"
		if [[ "$code" == "200" || "$code" == "302" ]]; then
			pass "$url returned $code"
		else
			fail "$url returned ${code:-curl-error}"
		fi
	done
}

check_r2_lifecycle() {
	section "R2 lifecycle"

	local lifecycle
	if ! lifecycle="$(cf r2 buckets lifecycle get home-lab-backup 2>&1)"; then
		printf '%s\n' "$lifecycle"
		fail "unable to read R2 lifecycle rules"
		return
	fi

	# R2 lifecycle ages are in seconds: 7 days = 604800, 120 days = 10368000.
	if jq -e '[.rules[]? | select(.enabled != false)
		| select(.abortMultipartUploadsTransition.condition.maxAge == 604800)] | length > 0' \
		<<<"$lifecycle" >/dev/null; then
		pass "R2 aborts incomplete multipart uploads after 7 days"
	else
		fail "R2 multipart abort lifecycle rule is missing"
	fi

	if jq -e '[.rules[]? | select(.enabled != false)
		| select((.conditions.prefix // "") == "velero/plain-talos/backups/")
		| select(.deleteObjectsTransition.condition.maxAge == 10368000)] | length > 0' \
		<<<"$lifecycle" >/dev/null; then
		pass "R2 expires velero/plain-talos/backups objects after 120 days"
	else
		fail "R2 velero/plain-talos/backups 120-day expiration rule is missing"
	fi

	# Kopia keeps long-lived blobs (kopia.repository.f, packs); any age-based
	# expiry that reaches velero/plain-talos/kopia/ corrupts the repositories.
	local kopia_expiry
	kopia_expiry="$(jq -r '.rules[]? | select(.enabled != false)
		| select(.deleteObjectsTransition != null)
		| (.conditions.prefix // "") as $prefix
		| select("velero/plain-talos/kopia/" | startswith($prefix))
		| .id' <<<"$lifecycle" 2>/dev/null || true)"
	if [[ -z "$kopia_expiry" ]]; then
		pass "no R2 expiration rule covers velero/plain-talos/kopia/"
	else
		fail "R2 expiration rule(s) cover velero/plain-talos/kopia/: ${kopia_expiry//$'\n'/, }"
	fi
}

check_rebuild_tabletop_inputs() {
	section "Rebuild tabletop inputs"

	for path in \
		"${ROOT_DIR}/.local/plain-talos-rebuild/kube/kubeconfig" \
		"${ROOT_DIR}/.local/plain-talos-rebuild/talosconfig" \
		"${ROOT_DIR}/.local/vault-init.json"; do
		if [[ -f "$path" ]]; then
			pass "$path exists"
		else
			fail "$path is missing"
		fi
	done

	if compgen -G "${ROOT_DIR}/.local/vault-snapshots/*.snap" >/dev/null; then
		pass "local Vault Raft snapshots exist"
	else
		fail "no local Vault Raft snapshots found"
	fi
}

check_restore_drill_evidence() {
	section "Restore drill evidence"

	if python "${ROOT_DIR}/dev/scripts/ci/restore-drill-status.py"; then
		pass "restore drill evidence is current"
	else
		fail "restore drill evidence check failed"
	fi
}

check_vault_recovery_material() {
	section "Vault recovery material"

	if python "${ROOT_DIR}/dev/scripts/ci/vault-material-status.py"; then
		pass "Vault recovery material handling is valid"
	else
		fail "Vault recovery material check failed"
	fi
}

usage() {
	cat <<EOF
Usage: $0 [daily|weekly|quarterly]

daily      Kubernetes, Flux, Ceph, Vault, Velero, snapshots, virtualization, platform API
weekly     daily checks plus public endpoints, R2 lifecycle, and Cloudflare inventory
quarterly  weekly checks plus local rebuild tabletop inputs
EOF
}

case "$MODE" in
daily | weekly | quarterly) ;;
-h | --help)
	usage
	exit 0
	;;
*)
	usage >&2
	exit 2
	;;
esac

require_command kubectl
require_command flux
require_command jq

if [[ "$MODE" == "weekly" || "$MODE" == "quarterly" ]]; then
	require_command curl
	require_command python
	require_command cf
fi

if [[ "$failed" == false ]]; then
	check_kubernetes
	check_flux
	check_ceph
	check_vault
	check_velero
	check_snapshots
	check_virtualization
	check_platform_api

	if [[ "$MODE" == "weekly" || "$MODE" == "quarterly" ]]; then
		check_public_endpoints
		check_r2_lifecycle
		section "Cloudflare inventory"
		if run_capture python "${ROOT_DIR}/dev/scripts/ops/cloudflare-inventory.py"; then
			pass "Cloudflare inventory matches expected ingress"
		else
			fail "Cloudflare inventory check failed"
		fi
	fi

	if [[ "$MODE" == "quarterly" ]]; then
		check_restore_drill_evidence
		check_vault_recovery_material
		check_rebuild_tabletop_inputs
	fi
fi

if [[ "$failed" == true ]]; then
	exit 1
fi

printf '\n[PASS] %s status check completed\n' "$MODE"
