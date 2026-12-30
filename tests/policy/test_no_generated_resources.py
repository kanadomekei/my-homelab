from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
GITOPS = ROOT / "k8s"

def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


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
