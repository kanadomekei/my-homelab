import re
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
GITOPS = ROOT / "platform/gitops"

WORKLOAD_REQUESTS = {
    ("platform.kanadome.com/v1alpha1", "ComputeInstance"),
    ("platform.kanadome.com/v1alpha1", "ComputeInstanceBackup"),
    ("platform.kanadome.com/v1alpha1", "DatabaseBranch"),
    ("platform.kanadome.com/v1alpha1", "DatabaseInstance"),
    ("postgresql.cnpg.io/v1", "Cluster"),
}

KUBEVIRT_GENERATED_KINDS = {
    "VirtualMachine",
    "VirtualMachineInstance",
}

BACKUP_SCHEDULES = {"manual", "daily", "weekly", "monthly"}
RETENTION_PATTERN = re.compile(r"^[1-9][0-9]*h$")


def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_resources_do_not_commit_generated_runtime_resources():
    offenders = []
    for path in yaml_files(GITOPS / "resources"):
        for document in load_documents(path):
            api_version = document.get("apiVersion", "")
            kind = document.get("kind")
            if (
                api_version.startswith("kubevirt.io/")
                and kind in KUBEVIRT_GENERATED_KINDS
            ):
                offenders.append(f"{path.relative_to(ROOT)}: {kind}")

    assert offenders == []


def test_platform_services_do_not_commit_workload_requests():
    offenders = []
    for path in yaml_files(GITOPS / "control-plane/services"):
        for document in load_documents(path):
            identity = (document.get("apiVersion", ""), document.get("kind", ""))
            if identity in WORKLOAD_REQUESTS:
                offenders.append(f"{path.relative_to(ROOT)}: {identity[1]}")

    assert offenders == []


def test_infrastructure_does_not_commit_workload_requests():
    offenders = []
    for path in yaml_files(GITOPS / "infrastructure"):
        if "upstream" in path.parts:
            continue
        for document in load_documents(path):
            identity = (document.get("apiVersion", ""), document.get("kind", ""))
            if identity in WORKLOAD_REQUESTS:
                offenders.append(f"{path.relative_to(ROOT)}: {identity[1]}")

    assert offenders == []


def test_resource_computeinstances_have_required_fields():
    offenders = []
    for path in yaml_files(GITOPS / "resources"):
        for document in load_documents(path):
            if document.get("kind") != "ComputeInstance":
                continue

            spec = document.get("spec", {})
            ssh = spec.get("access", {}).get("ssh", {})
            storage = spec.get("storage", {})
            backup = spec.get("backup", {})

            required = {
                "spec.image": spec.get("image"),
                "spec.size": spec.get("size"),
                "spec.power": spec.get("power"),
                "spec.access.ssh.username": ssh.get("username"),
                "spec.access.ssh.publicKeySecretRef.name": ssh.get(
                    "publicKeySecretRef", {}
                ).get("name"),
                "spec.storage.root or spec.storage.existingRootPVC": storage.get("root")
                or storage.get("existingRootPVC"),
            }
            missing = [field for field, value in required.items() if not value]
            if missing:
                offenders.append(f"{path.relative_to(ROOT)}: missing {', '.join(missing)}")

            if backup.get("enabled"):
                schedule = backup.get("schedule")
                retention = backup.get("retention")
                if schedule not in BACKUP_SCHEDULES:
                    offenders.append(
                        f"{path.relative_to(ROOT)}: invalid backup schedule {schedule!r}"
                    )
                if not retention or not RETENTION_PATTERN.match(str(retention)):
                    offenders.append(
                        f"{path.relative_to(ROOT)}: invalid backup retention {retention!r}"
                    )

    assert offenders == []


def test_velero_execution_results_are_not_committed_to_gitops():
    offenders = []
    for path in yaml_files(GITOPS):
        for document in load_documents(path):
            api_version = document.get("apiVersion", "")
            kind = document.get("kind")
            if api_version.startswith("velero.io/") and kind in {"Backup", "Restore"}:
                offenders.append(f"{path.relative_to(ROOT)}: {kind}")

    assert offenders == []


def test_cronjob_generated_jobs_are_not_committed_to_gitops():
    offenders = []
    for path in yaml_files(GITOPS):
        if "upstream" in path.parts:
            continue
        for document in load_documents(path):
            metadata = document.get("metadata", {})
            labels = metadata.get("labels", {})
            owner_references = metadata.get("ownerReferences", [])
            api_version = document.get("apiVersion", "")
            kind = document.get("kind", "")

            has_generated_job_labels = (
                "job-name" in labels or "controller-uid" in labels
            )
            has_runtime_owner = any(
                owner.get("kind") in {"CronJob", "Job"} for owner in owner_references
            )
            is_job_or_pod = (api_version, kind) in {
                ("batch/v1", "Job"),
                ("v1", "Pod"),
            }

            if is_job_or_pod and (has_generated_job_labels or has_runtime_owner):
                offenders.append(f"{path.relative_to(ROOT)}: {kind}")

    assert offenders == []
