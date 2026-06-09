from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
GITOPS = ROOT / "home-server/gitops"

GENERATED_KINDS = {
    "Backup",
    "Job",
    "Pod",
    "Restore",
    "VirtualMachineInstance",
}


def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_workloads_do_not_commit_generated_runtime_resources():
    offenders = []
    for path in yaml_files(GITOPS / "workloads"):
        for document in load_documents(path):
            kind = document.get("kind")
            if kind in GENERATED_KINDS:
                offenders.append(f"{path.relative_to(ROOT)}: {kind}")

    assert offenders == []


def test_velero_execution_results_are_not_committed_to_gitops():
    offenders = []
    for path in yaml_files(GITOPS):
        if "backup/velero" in path.as_posix():
            continue
        for document in load_documents(path):
            api_version = document.get("apiVersion", "")
            kind = document.get("kind")
            if api_version.startswith("velero.io/") and kind in {"Backup", "Restore"}:
                offenders.append(f"{path.relative_to(ROOT)}: {kind}")

    assert offenders == []
