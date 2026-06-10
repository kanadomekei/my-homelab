from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
WORKLOADS = ROOT / "home-server/gitops/workloads"
SMOKE = WORKLOADS / "databases/smoke/percona-mysql-smoke"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def load_documents(path: Path):
    with path.open() as stream:
        yield from (document for document in yaml.safe_load_all(stream) if document)


def test_percona_mysql_smoke_has_flux_kustomization():
    documents = list(load_documents(WORKLOADS / "flux-kustomizations.yaml"))
    smoke = next(
        document
        for document in documents
        if document["kind"] == "Kustomization"
        and document["metadata"]["name"] == "percona-mysql-smoke"
    )

    assert smoke["metadata"]["namespace"] == "flux-system"
    assert smoke["spec"]["path"] == (
        "./home-server/gitops/workloads/databases/smoke/percona-mysql-smoke"
    )
    assert smoke["spec"]["dependsOn"] == [{"name": "percona-mysql-operator"}]
    assert smoke["spec"]["prune"] is True
    assert smoke["spec"]["wait"] is True
    assert smoke["spec"]["healthChecks"] == [
        {
            "apiVersion": "ps.percona.com/v1",
            "kind": "PerconaServerMySQL",
            "name": "mysql-smoke",
            "namespace": "percona-mysql-system",
        }
    ]


def test_percona_mysql_smoke_is_small_namespace_scoped_mysql_percona_runtime():
    manifest = load_document(SMOKE / "perconaservermysql.yaml")

    assert manifest["apiVersion"] == "ps.percona.com/v1"
    assert manifest["kind"] == "PerconaServerMySQL"
    assert manifest["metadata"]["name"] == "mysql-smoke"
    assert manifest["metadata"]["namespace"] == "percona-mysql-system"
    assert manifest["metadata"]["labels"]["platform.kanadome.com/database-runtime"] == (
        "mysql-percona"
    )
    assert manifest["metadata"]["finalizers"] == [
        "percona.com/delete-mysql-pods-in-order",
        "percona.com/delete-mysql-pvc",
    ]

    spec = manifest["spec"]
    assert spec["crVersion"] == "1.1.0"
    assert spec["unsafeFlags"] == {
        "mysqlSize": True,
        "proxySize": True,
    }
    assert spec["mysql"]["clusterType"] == "group-replication"
    assert spec["mysql"]["size"] == 1
    assert spec["mysql"]["image"] == "percona/percona-server:8.4.8-8.1"
    assert spec["mysql"]["resources"]["limits"]["memory"] == "4Gi"
    assert spec["mysql"]["volumeSpec"]["persistentVolumeClaim"] == {
        "storageClassName": "ceph-block",
        "resources": {"requests": {"storage": "2Gi"}},
    }
    assert spec["proxy"]["haproxy"]["enabled"] is True
    assert spec["proxy"]["haproxy"]["size"] == 1
    assert spec["proxy"]["router"]["enabled"] is False
    assert spec["pmm"]["enabled"] is False
    assert spec["backup"] == {
        "enabled": False,
        "pitr": {"enabled": False},
    }
