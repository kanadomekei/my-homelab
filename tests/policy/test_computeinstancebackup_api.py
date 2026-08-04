from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
COMPUTEINSTANCE = (
    ROOT / "k8s/control-plane/services/compute/computeinstance"
)
BACKUP_AUTOMATION = (
    ROOT / "k8s/control-plane/services/compute/backup-automation"
)
LOCAL_BACKUP_HELPER = ROOT / "dev/scripts/ops/computeinstance-backup.sh"
GITOPS_BACKUP_HELPER = (
    ROOT
    / "k8s/control-plane/services/compute/backup-automation/scripts/computeinstance-backup.sh"
)


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        return [document for document in yaml.safe_load_all(stream) if document]


def test_computeinstancebackup_xrd_schema_is_minimal_and_safe():
    xrd = load_document(COMPUTEINSTANCE / "xrd-backup.yaml")
    version = xrd["spec"]["versions"][0]
    schema = version["schema"]["openAPIV3Schema"]
    spec = schema["properties"]["spec"]
    properties = spec["properties"]

    assert xrd["metadata"]["name"] == "computeinstancebackups.platform.kanadome.com"
    assert xrd["spec"]["names"]["kind"] == "ComputeInstanceBackup"
    assert xrd["spec"]["scope"] == "Namespaced"
    assert xrd["spec"]["defaultCompositionRef"]["name"] == (
        "standard-computeinstancebackup"
    )
    assert version["name"] == "v1alpha1"
    assert spec["required"] == ["mode", "powerPolicy", "targetRef"]
    assert properties["targetRef"]["required"] == ["name"]
    assert "name" in properties["targetRef"]["properties"]

    assert properties["mode"]["enum"] == ["StoppedSnapshot", "OnlineSnapshot"]
    assert properties["powerPolicy"]["enum"] == [
        "RequireStopped",
        "AutoStopStart",
        "SnapshotOnly",
    ]
    assert properties["retention"]["enum"] == [
        "24h",
        "168h",
        "672h",
        "2160h",
    ]


def test_computeinstancebackup_xrd_exposes_status_read_model():
    xrd = load_document(COMPUTEINSTANCE / "xrd-backup.yaml")
    version = xrd["spec"]["versions"][0]
    status = version["schema"]["openAPIV3Schema"]["properties"]["status"][
        "properties"
    ]
    printer_columns = {
        column["name"]: column["jsonPath"]
        for column in version["additionalPrinterColumns"]
    }

    assert status["phase"]["enum"] == [
        "Pending",
        "Validating",
        "Running",
        "Completed",
        "Failed",
    ]
    assert status["veleroBackupName"]["type"] == "string"
    assert status["csiSnapshotCount"]["type"] == "integer"
    assert status["csiSnapshotCount"]["minimum"] == 0
    assert status["reason"]["type"] == "string"
    assert status["message"]["type"] == "string"
    assert status["runnerJobName"]["type"] == "string"
    assert status["rootPVC"]["type"] == "string"
    assert status["sourceSpec"]["properties"]["image"]["type"] == "string"
    assert status["sourceSpec"]["properties"]["size"]["type"] == "string"
    assert status["sourceSpec"]["properties"]["sshUsername"]["type"] == "string"
    assert (
        status["sourceSpec"]["properties"]["sshPublicKeySecretName"]["type"]
        == "string"
    )

    assert printer_columns["Phase"] == ".status.phase"
    assert printer_columns["Backup"] == ".status.veleroBackupName"
    assert printer_columns["Snapshots"] == ".status.csiSnapshotCount"


def test_computeinstancebackup_xrd_is_included_in_kustomization():
    kustomization = load_document(COMPUTEINSTANCE / "kustomization.yaml")

    assert "composition-backup.yaml" in kustomization["resources"]
    assert "xrd-backup.yaml" in kustomization["resources"]


def test_computeinstancebackup_noop_composition_is_defined():
    composition = load_document(COMPUTEINSTANCE / "composition-backup.yaml")

    assert composition["metadata"]["name"] == "standard-computeinstancebackup"
    assert composition["spec"]["compositeTypeRef"] == {
        "apiVersion": "platform.kanadome.com/v1alpha1",
        "kind": "ComputeInstanceBackup",
    }
    assert composition["spec"]["mode"] == "Pipeline"
    assert composition["spec"]["pipeline"][0]["functionRef"]["name"] == (
        "function-auto-ready"
    )


def test_computeinstance_backup_helper_supports_require_stopped_guard():
    for helper in (LOCAL_BACKUP_HELPER, GITOPS_BACKUP_HELPER):
        script = helper.read_text()

        assert (
            'REQUIRE_STOPPED="${COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED:-false}"'
            in script
        )
        assert 'MODE="${COMPUTEINSTANCE_BACKUP_MODE:-StoppedSnapshot}"' in script
        assert "COMPUTEINSTANCE_BACKUP_MODE must be StoppedSnapshot or OnlineSnapshot" in script
        assert "COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED must be true or false" in script
        assert 'if [[ "$REQUIRE_STOPPED" == "true" ]]; then' in script
        assert "refuses to stop it" in script
        assert "OnlineSnapshot skips snapshot source Pod" in script
        assert "ComputeInstance/${NAME} remained online" in script
        assert (
            'BACKUP_RETENTION_OVERRIDE="${COMPUTEINSTANCE_BACKUP_RETENTION:-}"'
            in script
        )
        assert 'backup_retention="$BACKUP_RETENTION_OVERRIDE"' in script
        assert "Label SSH public key Secret" in script
        assert 'label "secret/${ssh_secret}"' in script


def test_computeinstance_backup_helper_fails_fast_on_terminal_velero_phases():
    for helper in (LOCAL_BACKUP_HELPER, GITOPS_BACKUP_HELPER):
        script = helper.read_text()

        assert "wait_for_velero_backup()" in script
        assert "Failed | FailedValidation | PartiallyFailed" in script
        assert 'entered terminal phase ${phase}${details}' in script
        assert 'while ((SECONDS < deadline))' in script
        assert 'timeout 10 kubectl -n velero get backups.velero.io "$BACKUP_NAME"' in script
        assert 'require_command timeout' in script
        assert "--request-timeout" not in script
        assert "--watch" not in script
        assert "sleep 5" in script
        assert 'kubectl -n velero wait "backups.velero.io/${BACKUP_NAME}"' not in script


def test_computeinstancebackup_controller_is_packaged_with_scripts():
    kustomization = load_document(BACKUP_AUTOMATION / "kustomization.yaml")
    configmap = kustomization["configMapGenerator"][0]

    assert "controller.yaml" in kustomization["resources"]
    assert (
        "computeinstance-backup-controller.sh=scripts/computeinstance-backup-controller.sh"
        in configmap["files"]
    )


def test_computeinstancebackup_controller_deployment_uses_script_configmap():
    deployment = load_document(BACKUP_AUTOMATION / "controller.yaml")
    pod_spec = deployment["spec"]["template"]["spec"]
    container = pod_spec["containers"][0]
    volume_names = {volume["name"]: volume for volume in pod_spec["volumes"]}
    env = {entry["name"]: entry for entry in container["env"]}

    assert deployment["kind"] == "Deployment"
    assert deployment["metadata"]["name"] == "computeinstance-backup-controller"
    assert deployment["spec"]["replicas"] == 0
    assert pod_spec["serviceAccountName"] == "computeinstance-backup"
    assert container["image"] == "alpine/k8s:1.34.1"
    assert container["command"] == [
        "/bin/bash",
        "/opt/computeinstance-backup/computeinstance-backup-controller.sh",
    ]
    assert env["COMPUTEINSTANCE_BACKUP_CONTROLLER_NAMESPACES"]["value"] == "vm-workloads"
    assert volume_names["scripts"]["configMap"]["name"] == "computeinstance-backup-scripts"


def test_computeinstancebackup_controller_rbac_allows_status_and_jobs():
    documents = load_documents(BACKUP_AUTOMATION / "rbac.yaml")
    vm_workloads_role = next(
        document
        for document in documents
        if document["kind"] == "Role"
        and document["metadata"]["namespace"] == "vm-workloads"
        and document["metadata"]["name"] == "computeinstance-backup"
    )
    controller_role = next(
        document
        for document in documents
        if document["kind"] == "Role"
        and document["metadata"]["namespace"] == "computeinstance-automation"
        and document["metadata"]["name"] == "computeinstance-backup-controller"
    )

    vm_resources = {
        resource
        for rule in vm_workloads_role["rules"]
        for resource in rule.get("resources", [])
    }
    controller_resources = {
        resource
        for rule in controller_role["rules"]
        for resource in rule.get("resources", [])
    }

    assert "computeinstancebackups" in vm_resources
    assert "computeinstancebackups/status" in vm_resources
    assert "computeinstancebackups/finalizers" in vm_resources
    assert "jobs" in controller_resources


def test_computeinstancebackup_controller_supports_power_policies():
    script = (
        BACKUP_AUTOMATION / "scripts/computeinstance-backup-controller.sh"
    ).read_text()

    expected_snippets = [
        "ensure_finalizer",
        "set_phase \"$namespace\" \"$name\" Validating",
        "fail_backup \"$namespace\" \"$name\" TargetRunning",
        '[[ -n "$vmi_phase" && "$power_policy" == "RequireStopped" ]]',
        'if [[ "$power_policy" == "AutoStopStart" ]]; then',
        'require_stopped="false"',
        'restart_after="true"',
        "create_runner_job",
        "COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED",
        "COMPUTEINSTANCE_BACKUP_MODE",
        "OnlineSnapshot requires powerPolicy SnapshotOnly",
        "TargetNotRunning",
        "COMPUTEINSTANCE_BACKUP_RETENTION",
        'value: "${require_stopped}"',
        "COMPUTEINSTANCE_BACKUP_RESTART_AFTER",
        'value: "${restart_after}"',
        "computeinstance-backup-scripts",
        'delete "job/${job}"',
        "backups.velero.io/${velero_backup}",
        "Velero Backup/${velero_backup}",
        "csiSnapshotCount",
        '"sourceSpec": {',
        '"sshPublicKeySecretName": "${source_ssh_secret}"',
        '"reason": "${reason:-${phase}}"',
        '"message": "${message:-${phase}}"',
    ]

    for snippet in expected_snippets:
        assert snippet in script
