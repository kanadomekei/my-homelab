from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
HARBOR = ROOT / "platform/gitops/control-plane/services/registry/harbor"


def load_yaml(name: str):
    with (HARBOR / name).open() as stream:
        return yaml.safe_load(stream)


def test_harbor_is_lan_https_and_uses_official_chart():
    repository = load_yaml("helmrepository.yaml")
    release = load_yaml("helmrelease.yaml")
    certificate = load_yaml("certificate.yaml")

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
    assert values["expose"]["type"] == "loadBalancer"
    assert values["expose"]["tls"] == {
        "enabled": True,
        "certSource": "secret",
        "secret": {"secretName": "harbor-tls"},
    }
    assert values["expose"]["loadBalancer"]["IP"] == "192.168.11.230"
    assert values["expose"]["loadBalancer"]["annotations"] == {
        "io.cilium/lb-ipam-ips": "192.168.11.230",
    }
    assert values["expose"]["loadBalancer"]["labels"] == {
        "exposure.kanadome.com/l2": "true",
        "exposure.kanadome.com/lb-pool": "platform-lan",
    }
    assert values["externalURL"] == "https://harbor.lan.kanadome.com"

    assert certificate["spec"]["secretName"] == "harbor-tls"
    assert certificate["spec"]["dnsNames"] == ["harbor.lan.kanadome.com"]
    assert certificate["spec"]["issuerRef"] == {
        "name": "letsencrypt-cloudflare-dns01",
        "kind": "ClusterIssuer",
    }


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
    robot_external_secret = load_yaml("robot-externalsecret.yaml")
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
    assert robot_external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert {
        item["remoteRef"]["key"] for item in robot_external_secret["spec"]["data"]
    } == {"harbor/robot/platform-publisher"}
    assert {
        item["secretKey"] for item in robot_external_secret["spec"]["data"]
    } == {"username", "password", "registry", "project", "expiresAt"}
    assert values["trivy"]["enabled"] is False
    assert values["metrics"]["enabled"] is True
    assert values["metrics"]["serviceMonitor"]["enabled"] is True


def test_harbor_operational_policy_is_documented():
    readme = (HARBOR / "README.md").read_text()

    assert "`platform`" in readme
    assert "`apps`" in readme
    assert "`vm-images`" in readme
    assert "digest-pinned image references" in readme
    assert "`latest` is not used" in readme
    assert "Do not use the Harbor admin account" in readme
    assert "robot$platform-publisher" in readme
