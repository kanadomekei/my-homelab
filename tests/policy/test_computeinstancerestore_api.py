from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
COMPUTEINSTANCE = (
    ROOT / "platform/gitops/control-plane/services/compute/computeinstance"
)
BACKUP_AUTOMATION = (
    ROOT / "platform/gitops/control-plane/services/compute/backup-automation"
)


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        return [document for document in yaml.safe_load_all(stream) if document]


def test_computeinstancerestore_xrd_schema_is_safe_by_default():
    xrd = load_document(COMPUTEINSTANCE / "xrd-restore.yaml")
    version = xrd["spec"]["versions"][0]
    schema = version["schema"]["openAPIV3Schema"]
    spec = schema["properties"]["spec"]
    target = spec["properties"]["target"]["properties"]
    status = schema["properties"]["status"]["properties"]

    assert xrd["metadata"]["name"] == "computeinstancerestores.platform.kanadome.com"
    assert xrd["spec"]["names"]["kind"] == "ComputeInstanceRestore"
    assert xrd["spec"]["scope"] == "Namespaced"
    assert xrd["spec"]["defaultCompositionRef"]["name"] == (
        "standard-computeinstancerestore"
    )
    assert spec["required"] == ["source", "target"]
    assert spec["properties"]["source"]["properties"]["backupRef"]["required"] == [
        "name"
    ]
    assert target["power"]["enum"] == ["Stopped"]
    assert target["lan"]["properties"]["enabled"]["enum"] == [False]
    assert status["phase"]["enum"] == [
        "Pending",
        "Validating",
        "RestoringPVC",
        "CreatingStoppedVM",
        "Completed",
        "Failed",
    ]
    assert status["veleroRestoreName"]["type"] == "string"
    assert status["runnerJobName"]["type"] == "string"
    assert status["source"]["properties"]["image"]["type"] == "string"
    assert status["source"]["properties"]["size"]["type"] == "string"
    assert status["source"]["properties"]["sshUsername"]["type"] == "string"
    assert (
        status["source"]["properties"]["sshPublicKeySecretName"]["type"]
        == "string"
    )


def test_computeinstancerestore_xrd_is_included_in_kustomization():
    kustomization = load_document(COMPUTEINSTANCE / "kustomization.yaml")

    assert "composition-restore.yaml" in kustomization["resources"]
    assert "xrd-restore.yaml" in kustomization["resources"]


def test_computeinstancerestore_noop_composition_is_defined():
    composition = load_document(COMPUTEINSTANCE / "composition-restore.yaml")

    assert composition["metadata"]["name"] == "standard-computeinstancerestore"
    assert composition["spec"]["compositeTypeRef"] == {
        "apiVersion": "platform.kanadome.com/v1alpha1",
        "kind": "ComputeInstanceRestore",
    }
    assert composition["spec"]["mode"] == "Pipeline"
    assert composition["spec"]["pipeline"][0]["functionRef"]["name"] == (
        "function-auto-ready"
    )


def test_computeinstancerestore_controller_is_packaged_with_scripts():
    kustomization = load_document(BACKUP_AUTOMATION / "kustomization.yaml")
    configmap = kustomization["configMapGenerator"][0]

    assert "restore-controller.yaml" in kustomization["resources"]
    assert "go-controller-candidate.yaml" in kustomization["resources"]
    assert (
        "computeinstance-restore.sh=scripts/computeinstance-restore.sh"
        in configmap["files"]
    )
    assert (
        "computeinstance-restore-controller.sh=scripts/computeinstance-restore-controller.sh"
        in configmap["files"]
    )


def test_computeinstancerestore_controller_deployment_uses_script_configmap():
    deployment = load_document(BACKUP_AUTOMATION / "restore-controller.yaml")
    pod_spec = deployment["spec"]["template"]["spec"]
    container = pod_spec["containers"][0]
    env = {entry["name"]: entry for entry in container["env"]}
    volume_names = {volume["name"]: volume for volume in pod_spec["volumes"]}

    assert deployment["kind"] == "Deployment"
    assert deployment["metadata"]["name"] == "computeinstance-restore-controller"
    assert deployment["spec"]["replicas"] == 0
    assert pod_spec["serviceAccountName"] == "computeinstance-backup"
    assert container["image"] == "alpine/k8s:1.34.1"
    assert container["command"] == [
        "/bin/bash",
        "/opt/computeinstance-backup/computeinstance-restore-controller.sh",
    ]
    assert env["COMPUTEINSTANCE_RESTORE_CONTROLLER_NAMESPACES"]["value"] == (
        "vm-workloads"
    )
    assert volume_names["scripts"]["configMap"]["name"] == "computeinstance-backup-scripts"


def test_computeinstance_go_controller_candidate_is_enabled_for_production():
    deployment = load_document(BACKUP_AUTOMATION / "go-controller-candidate.yaml")
    pod_spec = deployment["spec"]["template"]["spec"]
    container = pod_spec["containers"][0]

    assert deployment["metadata"]["name"] == (
        "computeinstance-automation-controller-candidate"
    )
    assert deployment["spec"]["replicas"] == 1
    assert pod_spec["serviceAccountName"] == "computeinstance-backup"
    assert pod_spec["imagePullSecrets"] == [
        {"name": "harbor-platform-publisher-pull-secret"}
    ]
    assert container["name"] == "manager"
    assert container["image"] == (
        "harbor.lan.kanadome.com/platform/computeinstance-automation"
        "@sha256:1724f39a26f2c7bb5c1ee3799ed21068f2048b7b87fdddf237aa1c4d078eff55"
    )
    assert "--controller-namespace=computeinstance-automation" in container["args"]
    assert "--leader-elect=false" in container["args"]
    assert not any(arg.startswith("--watch-label-selector=") for arg in container["args"])
    assert pod_spec["securityContext"]["runAsNonRoot"] is True


def test_computeinstance_go_controller_candidate_has_harbor_pull_secret():
    external_secret = load_document(BACKUP_AUTOMATION / "harbor-pullsecret-externalsecret.yaml")

    assert external_secret["metadata"]["namespace"] == "computeinstance-automation"
    assert external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert external_secret["spec"]["target"]["name"] == (
        "harbor-platform-publisher-pull-secret"
    )
    assert external_secret["spec"]["target"]["template"]["type"] == (
        "kubernetes.io/dockerconfigjson"
    )
    assert {
        item["remoteRef"]["key"] for item in external_secret["spec"]["data"]
    } == {"harbor/robot/platform-publisher"}


def test_computeinstancerestore_rbac_allows_restore_workflow():
    documents = load_documents(BACKUP_AUTOMATION / "rbac.yaml")
    vm_workloads_role = next(
        document
        for document in documents
        if document["kind"] == "Role"
        and document["metadata"]["namespace"] == "vm-workloads"
        and document["metadata"]["name"] == "computeinstance-backup"
    )
    velero_role = next(
        document
        for document in documents
        if document["kind"] == "Role"
        and document["metadata"]["namespace"] == "velero"
        and document["metadata"]["name"] == "computeinstance-backup"
    )
    cluster_role = next(
        document
        for document in documents
        if document["kind"] == "ClusterRole"
        and document["metadata"]["name"] == "computeinstance-backup-automation-read"
    )

    vm_resources = {
        resource
        for rule in vm_workloads_role["rules"]
        for resource in rule.get("resources", [])
    }
    velero_resources = {
        resource
        for rule in velero_role["rules"]
        for resource in rule.get("resources", [])
    }
    cluster_resources = {
        resource
        for rule in cluster_role["rules"]
        for resource in rule.get("resources", [])
    }
    kubevirt_rules = [
        rule for rule in cluster_role["rules"] if rule.get("apiGroups") == ["kubevirt.io"]
    ]

    assert "computeinstancerestores" in vm_resources
    assert "computeinstancerestores/status" in vm_resources
    assert "computeinstancerestores/finalizers" in vm_resources
    assert "restores" in velero_resources
    assert "namespaces" in cluster_resources
    assert "pods" in cluster_resources
    assert "services" in cluster_resources
    assert "secrets" in cluster_resources
    assert "persistentvolumeclaims" in cluster_resources
    assert "computeinstances" in cluster_resources
    assert "virtualmachines" in cluster_resources
    assert "virtualmachineinstances" in cluster_resources
    assert kubevirt_rules
    assert kubevirt_rules[0]["verbs"] == ["get", "list", "watch"]


def test_computeinstancerestore_scripts_enforce_safe_stopped_restore():
    runner = (
        BACKUP_AUTOMATION / "scripts/computeinstance-restore.sh"
    ).read_text()
    controller = (
        BACKUP_AUTOMATION / "scripts/computeinstance-restore-controller.sh"
    ).read_text()

    runner_snippets = [
        "restore namespace must differ from source namespace",
        "VirtualMachine/${TARGET_NAME} already exists",
        "VirtualMachineInstance/${TARGET_NAME} already exists",
        "Service/${TARGET_NAME}-ssh already exists",
        "PVC/${SOURCE_ROOT_PVC} already exists",
        "restored_pvc=\"$SOURCE_ROOT_PVC\"",
        "PVC/${restored_pvc} was not restored",
        "includedResources:",
        "persistentvolumeclaims",
        "secrets",
        "volumesnapshots.snapshot.storage.k8s.io",
        "volumesnapshotcontents.snapshot.storage.k8s.io",
        "restorePVs: true",
        "restore-pvc-bind",
        "Ensure SSH public key Secret",
        "Secret/${ssh_secret} restored into namespace/${RESTORE_NAMESPACE}",
        "publicKeySecretRef",
        "existingRootPVC: ${restored_pvc}",
        "power: Stopped",
        "enabled: false",
    ]
    controller_snippets = [
        "ensure_restore_finalizer",
        "set_restore_phase \"$namespace\" \"$name\" Validating",
        "target namespace must differ from restore request namespace",
        "target.power=Stopped",
        "target.lan.enabled=false",
        "IncompleteBackupSourceSpec",
        "COMPUTEINSTANCE_RESTORE_SOURCE_IMAGE",
        "COMPUTEINSTANCE_RESTORE_SOURCE_SSH_SECRET",
        "create_restore_runner_job",
        "restores.velero.io/${velero_restore}",
        "TargetVirtualMachineNotStopped",
        "TargetVirtualMachineInstanceRunning",
        "virtualmachine.kubevirt.io/${target_name}",
        "virtualmachineinstance.kubevirt.io/${target_name}",
        "ComputeInstance/${target_name} was created stopped",
        'delete "job/${job}"',
    ]

    for snippet in runner_snippets:
        assert snippet in runner
    for snippet in controller_snippets:
        assert snippet in controller
