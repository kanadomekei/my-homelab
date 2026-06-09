from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
COMPUTEINSTANCE = (
    ROOT / "home-server/gitops/platform/services/compute/computeinstance"
)
LOCAL_BACKUP_HELPER = ROOT / "home-server/scripts/ops/computeinstance-backup.sh"
GITOPS_BACKUP_HELPER = (
    ROOT
    / "home-server/gitops/platform/services/compute/backup-automation/scripts/computeinstance-backup.sh"
)


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def test_computeinstancebackup_xrd_schema_is_minimal_and_safe():
    xrd = load_document(COMPUTEINSTANCE / "xrd-backup.yaml")
    version = xrd["spec"]["versions"][0]
    schema = version["schema"]["openAPIV3Schema"]
    spec = schema["properties"]["spec"]
    properties = spec["properties"]

    assert xrd["metadata"]["name"] == "computeinstancebackups.platform.kanadome.com"
    assert xrd["spec"]["names"]["kind"] == "ComputeInstanceBackup"
    assert xrd["spec"]["scope"] == "Namespaced"
    assert version["name"] == "v1alpha1"
    assert spec["required"] == ["mode", "powerPolicy", "targetRef"]
    assert properties["targetRef"]["required"] == ["name"]
    assert "name" in properties["targetRef"]["properties"]

    assert properties["mode"]["enum"] == ["StoppedSnapshot"]
    assert properties["powerPolicy"]["enum"] == ["RequireStopped"]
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
    assert status["runnerJobName"]["type"] == "string"
    assert status["rootPVC"]["type"] == "string"

    assert printer_columns["Phase"] == ".status.phase"
    assert printer_columns["Backup"] == ".status.veleroBackupName"
    assert printer_columns["Snapshots"] == ".status.csiSnapshotCount"


def test_computeinstancebackup_xrd_is_included_in_kustomization():
    kustomization = load_document(COMPUTEINSTANCE / "kustomization.yaml")

    assert "xrd-backup.yaml" in kustomization["resources"]


def test_computeinstance_backup_helper_supports_require_stopped_guard():
    for helper in (LOCAL_BACKUP_HELPER, GITOPS_BACKUP_HELPER):
        script = helper.read_text()

        assert (
            'REQUIRE_STOPPED="${COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED:-false}"'
            in script
        )
        assert "COMPUTEINSTANCE_BACKUP_REQUIRE_STOPPED must be true or false" in script
        assert 'if [[ "$REQUIRE_STOPPED" == "true" ]]; then' in script
        assert "refuses to stop it" in script
