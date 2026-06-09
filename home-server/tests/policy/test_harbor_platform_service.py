from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
HARBOR = ROOT / "home-server/gitops/platform/services/registry/harbor"


def load_yaml(name: str):
    with (HARBOR / name).open() as stream:
        return yaml.safe_load(stream)


def test_harbor_is_cluster_internal_and_uses_official_chart():
    repository = load_yaml("helmrepository.yaml")
    release = load_yaml("helmrelease.yaml")

    assert repository["spec"]["url"] == "https://helm.goharbor.io"

    chart = release["spec"]["chart"]["spec"]
    assert chart["chart"] == "harbor"
    assert chart["version"] == "1.19.0"
    assert chart["sourceRef"] == {
        "kind": "HelmRepository",
        "name": "harbor",
        "namespace": "harbor",
    }

    values = release["spec"]["values"]
    assert values["expose"]["type"] == "clusterIP"
    assert values["expose"]["tls"]["enabled"] is False
    assert values["externalURL"] == "http://harbor.harbor.svc.cluster.local"


def test_harbor_uses_ceph_storage_and_retains_registry_data():
    values = load_yaml("helmrelease.yaml")["spec"]["values"]
    persistence = values["persistence"]

    assert persistence["enabled"] is True
    assert persistence["resourcePolicy"] == "keep"
    assert persistence["imageChartStorage"]["type"] == "filesystem"

    claims = persistence["persistentVolumeClaim"]
    assert claims["registry"]["storageClass"] == "ceph-block"
    assert claims["registry"]["size"] == "20Gi"
    assert claims["database"]["storageClass"] == "ceph-block"
    assert claims["redis"]["storageClass"] == "ceph-block"
    assert claims["jobservice"]["jobLog"]["storageClass"] == "ceph-block"


def test_harbor_secrets_are_vault_backed_and_not_plain_values():
    release = load_yaml("helmrelease.yaml")
    external_secret = load_yaml("externalsecret.yaml")
    values = release["spec"]["values"]

    assert values["existingSecretAdminPassword"] == "harbor-secrets"
    assert values["existingSecretSecretKey"] == "harbor-secrets"
    assert values["core"]["existingSecret"] == "harbor-secrets"
    assert values["core"]["existingXsrfSecret"] == "harbor-secrets"
    assert values["jobservice"]["existingSecret"] == "harbor-secrets"
    assert values["registry"]["existingSecret"] == "harbor-secrets"
    assert values["registry"]["credentials"]["existingSecret"] == "harbor-secrets"
    assert values["database"]["internal"]["existingSecret"] == "harbor-secrets"

    assert external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert {
        item["remoteRef"]["key"] for item in external_secret["spec"]["data"]
    } == {"harbor/config"}
    assert values["trivy"]["enabled"] is False
    assert values["metrics"]["enabled"] is True
    assert values["metrics"]["serviceMonitor"]["enabled"] is True
