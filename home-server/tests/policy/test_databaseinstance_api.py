from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
DATABASEINSTANCE = (
    ROOT / "home-server/gitops/platform/services/databases/databaseinstance"
)


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def test_databaseinstance_xrd_exposes_mvp_fields_and_status():
    xrd = load_document(DATABASEINSTANCE / "xrd.yaml")
    version = xrd["spec"]["versions"][0]
    spec_properties = version["schema"]["openAPIV3Schema"]["properties"]["spec"][
        "properties"
    ]
    status_properties = version["schema"]["openAPIV3Schema"]["properties"]["status"][
        "properties"
    ]
    printer_columns = {
        column["name"]: column["jsonPath"]
        for column in version["additionalPrinterColumns"]
    }

    assert xrd["spec"]["group"] == "platform.kanadome.com"
    assert xrd["spec"]["names"]["kind"] == "DatabaseInstance"
    assert xrd["spec"]["scope"] == "Namespaced"
    assert xrd["spec"]["defaultCompositionRef"]["name"] == (
        "cloudnativepg-databaseinstance"
    )
    assert spec_properties["engine"]["enum"] == ["postgres"]
    assert spec_properties["version"]["enum"] == ["17"]
    assert spec_properties["storage"]["properties"]["storageClass"]["enum"] == [
        "ceph-block"
    ]
    assert status_properties["rwServiceName"]["type"] == "string"
    assert status_properties["connectionSecretName"]["type"] == "string"
    assert status_properties["ready"]["type"] == "boolean"
    assert printer_columns["RWService"] == ".status.rwServiceName"
    assert printer_columns["Secret"] == ".status.connectionSecretName"


def test_databaseinstance_composition_renders_cloudnativepg_cluster():
    composition = load_document(DATABASEINSTANCE / "composition.yaml")
    template = composition["spec"]["pipeline"][0]["input"]["inline"]["template"]

    expected_snippets = [
        "apiVersion: postgresql.cnpg.io/v1",
        "kind: Cluster",
        "name: {{ $clusterName }}",
        "namespace: {{ $namespace }}",
        "instances: {{ $instances }}",
        "imageName: {{ $imageName | quote }}",
        "storageClass: {{ $storageClass }}",
        "database: {{ $databaseName }}",
        "owner: {{ $owner }}",
        "connectionSecretName: {{ $connectionSecretName | quote }}",
        "rwServiceName: {{ $rwServiceName | quote }}",
        "providerConfigRef:",
        "name: database-in-cluster",
    ]

    for snippet in expected_snippets:
        assert snippet in template

    assert composition["spec"]["compositeTypeRef"] == {
        "apiVersion": "platform.kanadome.com/v1alpha1",
        "kind": "DatabaseInstance",
    }
