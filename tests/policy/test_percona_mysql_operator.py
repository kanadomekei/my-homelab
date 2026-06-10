from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
PERCONA = ROOT / "platform/gitops/control-plane/services/databases/percona-mysql"
PLATFORM_FLUX = ROOT / "platform/gitops/control-plane/flux-kustomizations.yaml"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_percona_mysql_operator_is_operator_only_runtime_candidate():
    kustomization = load_document(PERCONA / "kustomization.yaml")
    resources = set(kustomization["resources"])

    assert resources == {
        "namespace.yaml",
        "helmrepository.yaml",
        "helmrelease.yaml",
    }

    rendered_files = {path.name for path in PERCONA.glob("*.yaml")}
    assert "perconaservermysql.yaml" not in rendered_files
    assert "databaseinstance.yaml" not in rendered_files


def test_percona_mysql_operator_helmrelease_watches_databaseinstance_namespaces():
    namespace = load_document(PERCONA / "namespace.yaml")
    repository = load_document(PERCONA / "helmrepository.yaml")
    release = load_document(PERCONA / "helmrelease.yaml")

    assert namespace["metadata"]["name"] == "percona-mysql-system"
    assert repository["spec"]["url"] == "https://percona.github.io/percona-helm-charts/"
    assert repository["metadata"]["namespace"] == "percona-mysql-system"

    assert release["metadata"]["name"] == "percona-mysql-operator"
    assert release["metadata"]["namespace"] == "percona-mysql-system"
    assert release["spec"]["chart"]["spec"]["chart"] == "ps-operator"
    assert release["spec"]["chart"]["spec"]["version"] == "1.1.0"
    assert release["spec"]["values"]["watchAllNamespaces"] is True
    assert release["spec"]["values"]["disableTelemetry"] is True


def test_percona_mysql_operator_flux_kustomization_waits_for_helmrelease():
    documents = list(load_documents(PLATFORM_FLUX))
    kustomization = next(
        document
        for document in documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "percona-mysql-operator"
    )

    assert kustomization["spec"]["path"] == (
        "./platform/gitops/control-plane/services/databases/percona-mysql"
    )
    assert kustomization["spec"]["prune"] is True
    assert kustomization["spec"]["wait"] is True
    assert kustomization["spec"]["healthChecks"] == [
        {
            "apiVersion": "helm.toolkit.fluxcd.io/v2",
            "kind": "HelmRelease",
            "name": "percona-mysql-operator",
            "namespace": "percona-mysql-system",
        }
    ]
