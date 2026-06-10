from pathlib import Path
import subprocess

import yaml


ROOT = Path(__file__).resolve().parents[3]
WORKLOADS = ROOT / "home-server/gitops/workloads"
SMOKE = WORKLOADS / "databases/smoke/database-branch-smoke"
SOURCE = SMOKE / "source"
PREVIEW = SMOKE / "preview"
GITOPS_HELPER = ROOT / "home-server/scripts/ops/databasebranch-preview-gitops.sh"
PREVIEW_WORKFLOW = ROOT / ".github/workflows/databasebranch-preview-gitops-pr.yaml"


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
        "./home-server/gitops/workloads/databases/smoke/database-branch-smoke/source"
    )
    assert source["spec"]["prune"] is True
    assert source["spec"]["wait"] is True
    assert {item["name"] for item in source["spec"]["dependsOn"]} == {
        "databaseinstance-service",
        "database-branch-service",
    }
    assert preview["metadata"]["namespace"] == "flux-system"
    assert preview["spec"]["path"] == (
        "./home-server/gitops/workloads/databases/smoke/database-branch-smoke/preview"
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


def test_databasebranch_smoke_preview_slot_is_empty_after_pr_close_cleanup():
    kustomization = load_document(PREVIEW / "kustomization.yaml")

    assert kustomization["resources"] == []
    assert not (PREVIEW / "databasebranch-pr-1.yaml").exists()
    assert not (PREVIEW / "preview-connection-check-job.yaml").exists()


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


def test_databasebranch_preview_gitops_helper_creates_and_deletes_manifest(tmp_path):
    preview_dir = tmp_path / "preview"

    subprocess.run(
        [
            str(GITOPS_HELPER),
            "create",
            "--preview-dir",
            str(preview_dir),
            "--namespace",
            "database-branch-smoke",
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

    manifest = load_document(preview_dir / "app-main-pr-123.yaml")
    kustomization = load_document(preview_dir / "kustomization.yaml")

    assert manifest["kind"] == "DatabaseBranch"
    assert manifest["metadata"]["name"] == "app-main-pr-123"
    assert manifest["metadata"]["namespace"] == "database-branch-smoke"
    assert manifest["metadata"]["annotations"]["platform.kanadome.com/app-repo"] == (
        "kanadomekei/example-app"
    )
    assert manifest["spec"]["sourceRef"]["name"] == "app-main"
    assert manifest["spec"]["ttl"] == "72h"
    assert kustomization["resources"] == ["app-main-pr-123.yaml"]

    subprocess.run(
        [
            str(GITOPS_HELPER),
            "delete",
            "--preview-dir",
            str(preview_dir),
            "--source",
            "app-main",
            "--pr",
            "123",
            "--app-repo",
            "kanadomekei/example-app",
        ],
        check=True,
        capture_output=True,
        text=True,
    )

    kustomization = load_document(preview_dir / "kustomization.yaml")
    assert not (preview_dir / "app-main-pr-123.yaml").exists()
    assert kustomization["resources"] == []


def test_databasebranch_preview_gitops_helper_rejects_unallowed_source(tmp_path):
    result = subprocess.run(
        [
            str(GITOPS_HELPER),
            "create",
            "--preview-dir",
            str(tmp_path / "preview"),
            "--namespace",
            "database-branch-smoke",
            "--source",
            "other-main",
            "--pr",
            "123",
            "--app-repo",
            "kanadomekei/example-app",
        ],
        check=False,
        capture_output=True,
        text=True,
    )

    assert result.returncode != 0
    assert "--source is not allowed: other-main" in result.stderr


def test_databasebranch_preview_workflow_opens_gitops_pr_without_cluster_writes():
    workflow = load_document(PREVIEW_WORKFLOW)
    text = PREVIEW_WORKFLOW.read_text()

    trigger = workflow.get("on", workflow.get(True))
    assert "workflow_dispatch" in trigger
    assert trigger["repository_dispatch"]["types"] == ["databasebranch-preview"]
    workflow_inputs = trigger["workflow_dispatch"]["inputs"]
    assert workflow_inputs["app-repo"]["required"] is True
    assert workflow_inputs["ttl"]["required"] is True
    assert workflow["permissions"] == {
        "contents": "write",
        "pull-requests": "write",
    }
    assert "github.event.client_payload.appRepo" in text
    assert "github.event.client_payload.sourceInstance" in text
    assert "DATABASEBRANCH_PREVIEW_ALLOWED_SOURCES: app-main" in text
    assert "databasebranch-preview-gitops.sh" in text
    assert "gh pr create" in text
    assert "kubectl kustomize" in text
    assert "kubectl apply" not in text
    assert "kubectl create" not in text
    assert "kubectl delete" not in text
