from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
GITOPS = ROOT / "home-server/gitops"


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def test_gitops_layers_exist_with_kustomizations():
    for layer in ("infrastructure", "platform", "workloads"):
        layer_path = GITOPS / layer
        assert layer_path.is_dir(), f"missing GitOps layer: {layer}"
        assert (layer_path / "README.md").is_file(), f"missing README for {layer}"
        assert (layer_path / "kustomization.yaml").is_file(), f"missing kustomization for {layer}"


def test_platform_root_does_not_reference_workload_instances():
    platform_root = GITOPS / "platform/kustomization.yaml"
    documents = list(load_documents(platform_root))
    assert len(documents) == 1
    resources = documents[0].get("resources", [])
    assert "workloads" not in resources
    assert all(not resource.startswith("../workloads") for resource in resources)


def test_platform_target_structure_exists():
    expected_paths = (
        "control-plane/crossplane/operator",
        "control-plane/crossplane/packages",
        "control-plane/kratix",
        "services/compute/computeinstance",
        "services/compute/vm-catalog/standard",
        "services/compute/backup-automation",
        "services/databases/cloudnative-pg",
        "services/databases/database-branch",
        "services/databases/databaseinstance",
        "services/registry/harbor",
        "services/virtual-clusters/vcluster-platform",
        "ui/crossview",
    )

    for relative_path in expected_paths:
        assert (GITOPS / "platform" / relative_path).is_dir(), (
            f"missing platform path: {relative_path}"
        )


def test_workload_computeinstances_stay_under_workloads():
    offenders = []
    for path in yaml_files(GITOPS):
        if "upstream" in path.parts:
            continue
        for document in load_documents(path):
            if document.get("kind") == "ComputeInstance" and "workloads" not in path.parts:
                offenders.append(str(path.relative_to(ROOT)))

    assert offenders == []
