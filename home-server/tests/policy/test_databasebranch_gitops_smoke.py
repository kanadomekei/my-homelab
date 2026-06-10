from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
WORKLOADS = ROOT / "home-server/gitops/workloads"
SMOKE = WORKLOADS / "databases/database-branch-smoke"
SOURCE = SMOKE / "source"
PREVIEW = SMOKE / "preview"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_databasebranch_smoke_has_ordered_flux_kustomizations():
    documents = list(load_documents(WORKLOADS / "flux-kustomizations.yaml"))
    source = next(
        document
        for document in documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "database-branch-smoke-source"
    )
    preview = next(
        document
        for document in documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "database-branch-smoke-preview"
    )

    assert source["metadata"]["namespace"] == "flux-system"
    assert source["spec"]["path"] == (
        "./home-server/gitops/workloads/databases/database-branch-smoke/source"
    )
    assert source["spec"]["prune"] is True
    assert source["spec"]["wait"] is True
    assert {item["name"] for item in source["spec"]["dependsOn"]} == {
        "databaseinstance-service",
        "database-branch-service",
    }
    assert preview["metadata"]["namespace"] == "flux-system"
    assert preview["spec"]["path"] == (
        "./home-server/gitops/workloads/databases/database-branch-smoke/preview"
    )
    assert preview["spec"]["prune"] is True
    assert preview["spec"]["wait"] is False
    assert preview["spec"]["dependsOn"] == [{"name": "database-branch-smoke-source"}]


def test_databasebranch_smoke_source_databaseinstance_is_minimal_postgres():
    instance = load_document(SOURCE / "databaseinstance.yaml")

    assert instance["kind"] == "DatabaseInstance"
    assert instance["metadata"]["name"] == "app-main"
    assert instance["metadata"]["namespace"] == "database-branch-smoke"
    assert instance["spec"]["engine"] == "postgres"
    assert instance["spec"]["version"] == "17"
    assert instance["spec"]["storage"] == {
        "size": "1Gi",
        "storageClass": "ceph-block",
    }
    assert instance["spec"]["database"] == {"name": "app", "owner": "app"}


def test_databasebranch_smoke_branch_and_preview_job_share_connection_secret():
    branch = load_document(PREVIEW / "databasebranch-pr-1.yaml")
    preview_job = load_document(PREVIEW / "preview-connection-check-job.yaml")

    expected_secret = branch["metadata"]["annotations"][
        "platform.kanadome.com/connection-secret"
    ]
    env = preview_job["spec"]["template"]["spec"]["containers"][0]["env"]
    database_url = next(item for item in env if item["name"] == "DATABASE_URL")

    assert branch["kind"] == "DatabaseBranch"
    assert branch["metadata"]["name"] == "app-main-pr-1"
    assert branch["spec"]["sourceRef"]["name"] == "app-main"
    assert branch["spec"]["mode"] == "SchemaOnly"
    assert branch["spec"]["ttl"] == "10m"
    assert branch["spec"]["database"] == {"name": "app", "owner": "app"}
    assert expected_secret == "app-main-pr-1-pg-app"
    assert database_url["valueFrom"]["secretKeyRef"] == {
        "name": expected_secret,
        "key": "uri",
    }


def test_databasebranch_smoke_seed_job_uses_source_connection_secret():
    seed_job = load_document(SOURCE / "source-schema-job.yaml")
    container = seed_job["spec"]["template"]["spec"]["containers"][0]
    env = {item["name"]: item for item in container["env"]}

    assert seed_job["kind"] == "Job"
    assert env["DATABASE_URL"]["valueFrom"]["secretKeyRef"] == {
        "name": "app-main-app",
        "key": "uri",
    }
    assert "branch_smoke_items" in container["args"][0]
