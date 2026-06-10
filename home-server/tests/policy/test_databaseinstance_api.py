from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
DATABASEINSTANCE = (
    ROOT / "home-server/gitops/platform/services/databases/databaseinstance"
)
PROVIDER_KUBERNETES = (
    ROOT
    / "home-server/gitops/platform/control-plane/crossplane/packages/provider-kubernetes.yaml"
)


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_databaseinstance_xrd_exposes_mvp_fields_and_status():
    xrd = load_document(DATABASEINSTANCE / "xrd.yaml")
    version = xrd["spec"]["versions"][0]
    spec_properties = version["schema"]["openAPIV3Schema"]["properties"]["spec"][
        "properties"
    ]
    status_properties = version["schema"]["openAPIV3Schema"]["properties"]["status"][
        "properties"
    ]
    validations = [
        validation["rule"]
        for validation in version["schema"]["openAPIV3Schema"]["properties"]["spec"][
            "x-kubernetes-validations"
        ]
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
    assert spec_properties["engine"]["enum"] == ["postgres", "mysql"]
    assert spec_properties["runtime"]["enum"] == [
        "postgres-cloudnativepg",
        "mysql-percona",
    ]
    assert spec_properties["version"]["enum"] == ["17", "8.4"]
    assert spec_properties["storage"]["properties"]["storageClass"]["enum"] == [
        "ceph-block"
    ]
    assert any(
        "self.engine == 'mysql' && self.version == '8.4'" in rule
        for rule in validations
    )
    assert any("self.runtime == 'mysql-percona'" in rule for rule in validations)
    assert any("self.instances == 1" in rule for rule in validations)
    assert status_properties["rwServiceName"]["type"] == "string"
    assert status_properties["connectionSecretName"]["type"] == "string"
    assert status_properties["ready"]["type"] == "boolean"
    assert status_properties["runtime"]["type"] == "string"
    assert printer_columns["Runtime"] == ".status.runtime"
    assert printer_columns["RWService"] == ".status.rwServiceName"
    assert printer_columns["Secret"] == ".status.connectionSecretName"


def test_databaseinstance_composition_renders_cloudnativepg_cluster():
    composition = load_document(DATABASEINSTANCE / "composition.yaml")
    template = composition["spec"]["pipeline"][0]["input"]["inline"]["template"]

    expected_snippets = [
        "apiVersion: postgresql.cnpg.io/v1",
        "kind: Cluster",
        'platform.kanadome.com/database-runtime: {{ $runtime }}',
        "name: {{ $clusterName }}",
        "namespace: {{ $namespace }}",
        "instances: {{ $instances }}",
        "imageName: {{ $imageName | quote }}",
        "storageClass: {{ $storageClass }}",
        "database: {{ $databaseName }}",
        "owner: {{ $owner }}",
        "connectionSecretName: {{ $connectionSecretName | quote }}",
        "runtime: {{ $runtime | quote }}",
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


def test_databaseinstance_composition_renders_percona_mysql_cluster():
    composition = load_document(DATABASEINSTANCE / "composition.yaml")
    template = composition["spec"]["pipeline"][0]["input"]["inline"]["template"]

    expected_snippets = [
        'if eq $runtime "mysql-percona"',
        "kind: ExtraResources",
        "mysql-app-password:",
        "mysql-runtime-secret:",
        'setResourceNameAnnotation "mysql-cluster"',
        'setResourceNameAnnotation "mysql-app-password-secret"',
        'setResourceNameAnnotation "mysql-init-job"',
        'setResourceNameAnnotation "connection-secret"',
        "apiVersion: ps.percona.com/v1",
        "kind: PerconaServerMySQL",
        "crVersion: 1.1.0",
        "secretsName: {{ $runtimeSecretName }}",
        "clusterType: group-replication",
        "image: {{ $imageName }}",
        "percona/percona-server:8.4.8-8.1",
        "platform.kanadome.com/database-runtime: {{ $runtime }}",
        "storageClassName: {{ $storageClass }}",
        "enabled: false",
        "pitr:",
        "policy: DeriveFromCelQuery",
        "object.status.state == 'ready'",
        "apiVersion: batch/v1",
        "kind: Job",
        "mysql_ready=false",
        "CREATE DATABASE IF NOT EXISTS",
        "\\`{{ $databaseName }}\\`",
        "CREATE USER IF NOT EXISTS",
        "host:",
        "port: \"3306\"",
        "username:",
        "password:",
        "uri:",
        "name: database-in-cluster",
    ]

    for snippet in expected_snippets:
        assert snippet in template


def test_provider_kubernetes_can_manage_database_runtime_crds():
    documents = list(load_documents(PROVIDER_KUBERNETES))
    role = next(
        document
        for document in documents
        if document["kind"] == "ClusterRole"
        and document["metadata"]["name"] == "provider-kubernetes-compute"
    )

    def has_rule(api_group, resource):
        for rule in role["rules"]:
            if api_group in rule["apiGroups"] and resource in rule["resources"]:
                verbs = set(rule["verbs"])
                return {"get", "list", "watch", "create", "update", "patch", "delete"} <= verbs
        return False

    assert has_rule("postgresql.cnpg.io", "clusters")
    assert has_rule("ps.percona.com", "perconaservermysqls")
    assert has_rule("batch", "jobs")
