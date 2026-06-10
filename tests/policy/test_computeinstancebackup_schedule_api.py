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


def test_computeinstancebackupschedule_xrd_schema_is_minimal():
    xrd = load_document(COMPUTEINSTANCE / "xrd-backup-schedule.yaml")
    version = xrd["spec"]["versions"][0]
    schema = version["schema"]["openAPIV3Schema"]
    spec = schema["properties"]["spec"]
    properties = spec["properties"]
    status = schema["properties"]["status"]["properties"]

    assert xrd["metadata"]["name"] == (
        "computeinstancebackupschedules.platform.kanadome.com"
    )
    assert xrd["spec"]["names"]["kind"] == "ComputeInstanceBackupSchedule"
    assert xrd["spec"]["scope"] == "Namespaced"
    assert xrd["spec"]["defaultCompositionRef"]["name"] == (
        "standard-computeinstancebackupschedule"
    )
    assert spec["required"] == ["powerPolicy", "schedule", "targetRef"]
    assert properties["schedule"]["enum"] == ["daily", "weekly", "monthly"]
    assert properties["mode"]["default"] == "StoppedSnapshot"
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
    assert properties["suspend"]["default"] is False

    assert status["phase"]["enum"] == ["Pending", "Ready", "Failed"]
    assert status["cronJobName"]["type"] == "string"
    assert status["cron"]["type"] == "string"
    assert status["timeZone"]["type"] == "string"


def test_computeinstancebackupschedule_xrd_is_included_in_kustomization():
    kustomization = load_document(COMPUTEINSTANCE / "kustomization.yaml")

    assert "composition-backup-schedule.yaml" in kustomization["resources"]
    assert "xrd-backup-schedule.yaml" in kustomization["resources"]


def test_computeinstancebackupschedule_noop_composition_is_defined():
    composition = load_document(COMPUTEINSTANCE / "composition-backup-schedule.yaml")

    assert composition["metadata"]["name"] == (
        "standard-computeinstancebackupschedule"
    )
    assert composition["spec"]["compositeTypeRef"] == {
        "apiVersion": "platform.kanadome.com/v1alpha1",
        "kind": "ComputeInstanceBackupSchedule",
    }
    assert composition["spec"]["mode"] == "Pipeline"
    assert composition["spec"]["pipeline"][0]["functionRef"]["name"] == (
        "function-auto-ready"
    )


def test_computeinstancebackupschedule_controller_is_packaged():
    kustomization = load_document(BACKUP_AUTOMATION / "kustomization.yaml")
    configmap = kustomization["configMapGenerator"][0]

    assert "schedule-controller.yaml" in kustomization["resources"]
    assert (
        "computeinstance-backup-schedule-controller.sh=scripts/"
        "computeinstance-backup-schedule-controller.sh"
    ) in configmap["files"]
    assert (
        "computeinstance-backup-schedule-runner.sh=scripts/"
        "computeinstance-backup-schedule-runner.sh"
    ) in configmap["files"]


def test_computeinstancebackupschedule_controller_deployment_uses_script_configmap():
    deployment = load_document(BACKUP_AUTOMATION / "schedule-controller.yaml")
    pod_spec = deployment["spec"]["template"]["spec"]
    container = pod_spec["containers"][0]
    env = {entry["name"]: entry for entry in container["env"]}
    volume_names = {volume["name"]: volume for volume in pod_spec["volumes"]}

    assert deployment["metadata"]["name"] == (
        "computeinstance-backup-schedule-controller"
    )
    assert deployment["spec"]["replicas"] == 0
    assert pod_spec["serviceAccountName"] == "computeinstance-backup"
    assert container["image"] == "alpine/k8s:1.34.1"
    assert container["command"] == [
        "/bin/bash",
        "/opt/computeinstance-backup/computeinstance-backup-schedule-controller.sh",
    ]
    assert env["COMPUTEINSTANCE_BACKUP_SCHEDULE_CONTROLLER_NAMESPACES"]["value"] == (
        "vm-workloads"
    )
    assert volume_names["scripts"]["configMap"]["name"] == (
        "computeinstance-backup-scripts"
    )


def test_computeinstancebackupschedule_rbac_allows_schedule_workflow():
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
    create_rules = [
        rule
        for rule in vm_workloads_role["rules"]
        if "create" in rule.get("verbs", [])
    ]
    controller_resources = {
        resource
        for rule in controller_role["rules"]
        for resource in rule.get("resources", [])
    }

    assert "computeinstancebackupschedules" in vm_resources
    assert "computeinstancebackupschedules/status" in vm_resources
    assert "computeinstancebackupschedules/finalizers" in vm_resources
    assert any(
        "computeinstancebackups" in rule.get("resources", [])
        for rule in create_rules
    )
    assert "cronjobs" in controller_resources


def test_computeinstancebackupschedule_scripts_create_one_shot_backups():
    controller = (
        BACKUP_AUTOMATION
        / "scripts/computeinstance-backup-schedule-controller.sh"
    ).read_text()
    runner = (
        BACKUP_AUTOMATION
        / "scripts/computeinstance-backup-schedule-runner.sh"
    ).read_text()

    controller_snippets = [
        "computeinstancebackupschedules.platform.kanadome.com",
        "cron_for_schedule",
        "daily)",
        "weekly)",
        "monthly)",
        "apply_schedule_cronjob",
        "COMPUTEINSTANCE_BACKUP_SCHEDULE_POWER_POLICY",
        "COMPUTEINSTANCE_BACKUP_SCHEDULE_MODE",
        "OnlineSnapshot requires powerPolicy SnapshotOnly",
        "delete \"cronjob/${job}\"",
        "computeinstance-backup-schedule-runner.sh",
        '"phase": "Ready"',
    ]
    runner_snippets = [
        "kind: ComputeInstanceBackup",
        "mode: ${MODE}",
        "powerPolicy: ${POWER_POLICY}",
        "retention: ${RETENTION}",
        "platform.kanadome.com/computeinstance-backup-schedule",
    ]

    for snippet in controller_snippets:
        assert snippet in controller
    for snippet in runner_snippets:
        assert snippet in runner
