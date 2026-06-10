from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
GITOPS = ROOT / "platform/gitops"


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def yaml_files(root: Path):
    yield from root.rglob("*.yaml")
    yield from root.rglob("*.yml")


def test_gitops_layers_exist_with_kustomizations():
    for layer in ("infrastructure", "control-plane", "resources"):
        layer_path = GITOPS / layer
        assert layer_path.is_dir(), f"missing GitOps layer: {layer}"
        assert (layer_path / "README.md").is_file(), f"missing README for {layer}"
        assert (layer_path / "kustomization.yaml").is_file(), f"missing kustomization for {layer}"


def test_control_plane_root_does_not_reference_resource_instances():
    control_plane_root = GITOPS / "control-plane/kustomization.yaml"
    documents = list(load_documents(control_plane_root))
    assert len(documents) == 1
    resources = documents[0].get("resources", [])
    assert "resources" not in resources
    assert all(not resource.startswith("../resources") for resource in resources)


def test_platform_target_structure_exists():
    expected_paths = (
        "crossplane/operator",
        "crossplane/packages",
        "kratix",
        "services/compute/computeinstance",
        "services/compute/vm-catalog/standard",
        "services/compute/backup-automation",
        "services/databases/cloudnative-pg",
        "services/databases/database-branch",
        "services/databases/databaseinstance",
        "services/databases/percona-mysql",
        "services/registry/harbor",
        "services/virtual-clusters/vcluster-platform",
        "ui/crossview",
        "ui/kubevirt-manager",
    )

    for relative_path in expected_paths:
        assert (GITOPS / "control-plane" / relative_path).is_dir(), (
            f"missing platform path: {relative_path}"
        )


def test_resources_use_resource_type_then_environment_layout():
    expected_paths = (
        "apps/production/flux-operator",
        "apps/production/kite",
        "apps/production/wasmcloud",
        "databases/smoke/postgres-smoke",
        "databases/smoke/database-branch-smoke/source",
        "databases/smoke/database-branch-smoke/preview",
        "databases/smoke/percona-mysql-smoke",
        "virtual-clusters/dev/dev-vcluster",
        "vms/production/debian-12-lan",
    )
    legacy_paths = (
        "apps/flux-operator",
        "apps/kite",
        "apps/wasmcloud",
        "databases/postgres-smoke",
        "databases/database-branch-smoke",
        "virtual-clusters/dev-vcluster",
        "vm",
    )

    for relative_path in expected_paths:
        assert (GITOPS / "resources" / relative_path).is_dir(), (
            f"missing resource path: {relative_path}"
        )
    for relative_path in legacy_paths:
        assert not (GITOPS / "resources" / relative_path).exists(), (
            f"legacy resource path should not exist: {relative_path}"
        )


def test_kubevirt_manager_is_platform_ui_kustomization():
    platform_documents = list(load_documents(GITOPS / "control-plane/flux-kustomizations.yaml"))
    infrastructure_documents = list(
        load_documents(GITOPS / "infrastructure/virtualization/flux-kustomizations.yaml")
    )

    platform_kustomization = next(
        document
        for document in platform_documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "kubevirt-manager"
    )
    infrastructure_matches = [
        document
        for document in infrastructure_documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "kubevirt-manager"
    ]

    assert infrastructure_matches == []
    assert platform_kustomization["spec"]["path"] == (
        "./platform/gitops/control-plane/ui/kubevirt-manager"
    )
    assert {item["name"] for item in platform_kustomization["spec"]["dependsOn"]} == {
        "cdi-instance",
        "kubevirt-instance",
    }
    assert platform_kustomization["spec"]["prune"] is True
    assert platform_kustomization["spec"]["wait"] is True


def test_computeinstances_stay_under_resources():
    offenders = []
    for path in yaml_files(GITOPS):
        if "upstream" in path.parts:
            continue
        for document in load_documents(path):
            if document.get("kind") == "ComputeInstance" and "resources" not in path.parts:
                offenders.append(str(path.relative_to(ROOT)))

    assert offenders == []
