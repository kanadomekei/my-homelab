from pathlib import Path
import subprocess

import yaml


ROOT = Path(__file__).resolve().parents[3]
DATABASE_BRANCH = (
    ROOT / "home-server/gitops/platform/services/databases/database-branch"
)
EXAMPLES = ROOT / "home-server/examples/database-branch"
GENERATOR = ROOT / "home-server/scripts/ops/databasebranch-preview-yaml.sh"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_databasebranch_crd_exposes_schema_only_ttl_api_and_status():
    crd = load_document(DATABASE_BRANCH / "crd.yaml")
    version = crd["spec"]["versions"][0]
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

    assert crd["spec"]["group"] == "platform.kanadome.com"
    assert crd["spec"]["names"]["kind"] == "DatabaseBranch"
    assert crd["spec"]["scope"] == "Namespaced"
    assert version["subresources"] == {"status": {}}
    assert spec_properties["sourceRef"]["required"] == ["name"]
    assert spec_properties["mode"]["enum"] == ["SchemaOnly"]
    assert spec_properties["mode"]["default"] == "SchemaOnly"
    assert spec_properties["ttl"]["default"] == "72h"
    assert "[0-9]+m" in spec_properties["ttl"]["pattern"]
    assert spec_properties["storage"]["properties"]["storageClass"]["enum"] == [
        "ceph-block"
    ]
    assert status_properties["phase"]["type"] == "string"
    assert status_properties["engine"]["type"] == "string"
    assert status_properties["runtime"]["type"] == "string"
    assert status_properties["connectionSecretName"]["type"] == "string"
    assert status_properties["schemaCopyJobName"]["type"] == "string"
    assert status_properties["expiresAt"]["format"] == "date-time"
    assert printer_columns["Source"] == ".spec.sourceRef.name"
    assert printer_columns["Phase"] == ".status.phase"
    assert printer_columns["Secret"] == ".status.connectionSecretName"


def test_databasebranch_controller_uses_digest_pinned_harbor_image():
    deployment = load_document(DATABASE_BRANCH / "deployment.yaml")

    assert deployment["kind"] == "Deployment"
    assert deployment["metadata"]["name"] == "database-branch-controller"
    assert deployment["metadata"]["namespace"] == "database-branch-system"
    assert deployment["spec"]["replicas"] == 1

    container = deployment["spec"]["template"]["spec"]["containers"][0]
    assert container["name"] == "manager"
    assert container["image"].startswith(
        "harbor.lan.kanadome.com/platform/database-branch-controller@sha256:"
    )
    assert "--leader-elect=false" in container["args"]


def test_databasebranch_controller_has_required_runtime_permissions():
    documents = list(load_documents(DATABASE_BRANCH / "rbac.yaml"))
    cluster_role = next(
        document
        for document in documents
        if document["kind"] == "ClusterRole"
        and document["metadata"]["name"] == "database-branch-controller"
    )
    rules = cluster_role["rules"]

    def has_rule(api_group, resource, verbs):
        return any(
            api_group in rule.get("apiGroups", [])
            and resource in rule.get("resources", [])
            and set(verbs).issubset(set(rule.get("verbs", [])))
            for rule in rules
        )

    assert has_rule("platform.kanadome.com", "databasebranches", ["get", "list", "watch"])
    assert has_rule("platform.kanadome.com", "databasebranches/status", ["patch", "update"])
    assert has_rule("platform.kanadome.com", "databaseinstances", ["get", "list", "watch"])
    assert has_rule("postgresql.cnpg.io", "clusters", ["create", "delete", "get"])
    assert has_rule("ps.percona.com", "perconaservermysqls", ["create", "delete", "get"])
    assert has_rule("batch", "jobs", ["create", "delete", "get"])
    assert has_rule("", "secrets", ["create", "delete", "get", "patch", "update"])


def test_databasebranch_pr_preview_generator_outputs_branch_request():
    result = subprocess.run(
        [
            str(GENERATOR),
            "--namespace",
            "app-preview",
            "--source",
            "app-main",
            "--pr",
            "123",
            "--app-repo",
            "kanadomekei/example-app",
            "--database",
            "app",
            "--owner",
            "app",
            "--ttl",
            "72h",
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    manifest = yaml.safe_load(result.stdout)

    assert manifest["kind"] == "DatabaseBranch"
    assert manifest["metadata"]["name"] == "app-main-pr-123"
    assert manifest["metadata"]["namespace"] == "app-preview"
    assert manifest["metadata"]["labels"]["platform.kanadome.com/preview"] == "true"
    assert manifest["metadata"]["labels"]["platform.kanadome.com/pr-number"] == "123"
    assert (
        manifest["metadata"]["annotations"]["platform.kanadome.com/app-repo"]
        == "kanadomekei/example-app"
    )
    assert (
        manifest["metadata"]["annotations"]["platform.kanadome.com/connection-secret"]
        == "app-main-pr-123-pg-app"
    )
    assert manifest["spec"]["sourceRef"]["name"] == "app-main"
    assert manifest["spec"]["mode"] == "SchemaOnly"
    assert manifest["spec"]["ttl"] == "72h"
    assert manifest["spec"]["database"] == {"name": "app", "owner": "app"}


def test_databasebranch_preview_examples_reference_branch_secret():
    branch = load_document(EXAMPLES / "databasebranch-pr-123.yaml")
    deployment = load_document(EXAMPLES / "preview-app-deployment.yaml")

    secret_name = branch["metadata"]["annotations"][
        "platform.kanadome.com/connection-secret"
    ]
    container = deployment["spec"]["template"]["spec"]["containers"][0]
    database_url_env = next(env for env in container["env"] if env["name"] == "DATABASE_URL")

    assert branch["kind"] == "DatabaseBranch"
    assert branch["spec"]["mode"] == "SchemaOnly"
    assert (
        branch["metadata"]["annotations"]["platform.kanadome.com/app-repo"]
        == "kanadomekei/example-app"
    )
    assert database_url_env["valueFrom"]["secretKeyRef"] == {
        "name": secret_name,
        "key": "uri",
    }
