from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
METRICS_SERVER = ROOT / "k8s/infrastructure/observability/metrics-server"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def test_metrics_server_is_included_in_infrastructure():
    infrastructure = load_document(ROOT / "k8s/infrastructure/kustomization.yaml")

    assert "observability/metrics-server" in infrastructure["resources"]


def test_metrics_server_uses_official_chart_with_secure_aggregation_tls():
    repository = load_document(METRICS_SERVER / "helmrepository.yaml")
    release = load_document(METRICS_SERVER / "helmrelease.yaml")
    values = release["spec"]["values"]

    assert repository["spec"]["url"] == (
        "https://kubernetes-sigs.github.io/metrics-server"
    )
    assert release["metadata"]["namespace"] == "kube-system"
    assert release["spec"]["chart"]["spec"]["version"] == "3.13.1"
    assert values["apiService"] == {
        "create": True,
        "insecureSkipTLSVerify": False,
    }
    assert values["tls"]["type"] == "helm"
    assert "--kubelet-insecure-tls" not in values.get("args", [])


def test_metrics_server_is_redundant_and_spread_across_nodes():
    release = load_document(METRICS_SERVER / "helmrelease.yaml")
    values = release["spec"]["values"]

    assert values["replicas"] == 2
    assert values["podDisruptionBudget"] == {
        "enabled": True,
        "minAvailable": 1,
    }
    assert values["topologySpreadConstraints"][0]["topologyKey"] == (
        "kubernetes.io/hostname"
    )
