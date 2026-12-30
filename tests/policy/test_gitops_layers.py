from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
GITOPS = ROOT / "k8s"


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def test_computeinstances_stay_under_resources():
    offenders = []
    for path in yaml_files(GITOPS):
        if "upstream" in path.parts:
            continue
        for document in load_documents(path):
            if document.get("kind") == "ComputeInstance" and "resources" not in path.parts:
                offenders.append(str(path.relative_to(ROOT)))

    assert offenders == []
