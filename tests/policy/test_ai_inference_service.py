from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
BRIDGE = ROOT / "k8s/control-plane/services/ai/inference-bridge"
INFERENCE_HOST = ROOT / "hosts/rtx4070"


def load_documents(path: Path):
    """Load all non-empty YAML documents from a file."""
    with path.open() as stream:
        return [document for document in yaml.safe_load_all(stream) if document]


def test_inference_bridge_flux_kustomization_is_registered():
    """Verify the inference bridge is wired into control-plane Flux Kustomizations."""
    documents = load_documents(ROOT / "k8s/control-plane/flux-kustomizations.yaml")
    matches = [
        document
        for document in documents
        if document.get("kind") == "Kustomization"
        and document.get("metadata", {}).get("name") == "litellm-service"
    ]
    assert len(matches) == 1
    spec = matches[0]["spec"]
    assert spec["path"] == "./k8s/control-plane/services/ai/inference-bridge"
    assert spec["prune"] is True
    assert spec["suspend"] is False


def test_rtx4070_bridge_uses_selectorless_services_and_endpointslices():
    """Verify the RTX 4070 bridge exposes selector-less Services with matching EndpointSlices."""
    documents = load_documents(BRIDGE / "rtx4070-bridge.yaml")
    services = {
        document["metadata"]["name"]: document
        for document in documents
        if document["kind"] == "Service"
    }
    slices = {
        document["metadata"]["labels"]["kubernetes.io/service-name"]: document
        for document in documents
        if document["kind"] == "EndpointSlice"
    }

    assert set(services) == {"llm-rtx4070", "gpu-exporter-rtx4070"}
    assert set(slices) == {"llm-rtx4070", "gpu-exporter-rtx4070"}

    for name, service in services.items():
        assert "selector" not in service["spec"]
        endpoint_slice = slices[name]
        assert endpoint_slice["addressType"] == "IPv4"
        assert endpoint_slice["endpoints"][0]["addresses"] == ["192.168.11.16"]

    assert slices["llm-rtx4070"]["ports"][0]["port"] == 8080
    assert slices["gpu-exporter-rtx4070"]["ports"][0]["port"] == 9835


def load_quadlet(path: Path):
    """Return the [Container] settings of a Quadlet file as key -> list of values."""
    settings = {}
    section = None
    for line in path.read_text().splitlines():
        if line.startswith("["):
            section = line
        elif section == "[Container]" and "=" in line and not line.startswith("#"):
            key, value = line.split("=", 1)
            settings.setdefault(key, []).append(value)
    return settings


def test_ubuntu_inference_host_quadlet_is_pinned_and_self_contained():
    """Verify the PC stack pins digests, limits exposure, and uses CDI for the GPU."""
    services = {
        path.stem: load_quadlet(path)
        for path in (INFERENCE_HOST / "quadlet").glob("*.container")
    }

    assert set(services) == {
        "llama-swap",
        "open-webui",
        "searxng",
        "nvidia-gpu-exporter",
    }
    for service in services.values():
        assert "@sha256:" in service["Image"][0]
        # Tokens come from Podman secrets, never from the file.
        for variable in service.get("Environment", []):
            assert not variable.split("=")[0].endswith(("_KEY", "_SECRET"))

    assert services["llama-swap"]["PublishPort"] == ["0.0.0.0:8080:8080"]
    assert services["open-webui"]["PublishPort"] == ["127.0.0.1:3000:8080"]
    assert "PublishPort" not in services["searxng"]
    assert services["nvidia-gpu-exporter"]["PublishPort"] == ["0.0.0.0:9835:9835"]

    for name in ("llama-swap", "nvidia-gpu-exporter"):
        assert services[name]["AddDevice"] == ["nvidia.com/gpu=all"]


def test_ubuntu_inference_host_llama_swap_requires_key_and_defines_roles():
    """Verify llama-swap needs an API key from the environment and maps each role once."""
    config = load_documents(INFERENCE_HOST / "llama-swap/config.yaml")[0]

    assert config["apiKeys"] == ["${env.INFERENCE_API_KEY}"]
    aliases = [
        alias
        for model in config["models"].values()
        for alias in model.get("aliases", [])
    ]
    assert sorted(aliases) == ["chat", "code", "embed"]


def test_open_webui_backup_is_scheduled_and_catches_up():
    """Verify the chat backup runs daily, catches up after downtime, and is installed."""
    timer = (INFERENCE_HOST / "systemd/open-webui-backup.timer").read_text()
    service = (INFERENCE_HOST / "systemd/open-webui-backup.service").read_text()

    assert "OnCalendar=*-*-* 04:30" in timer
    assert "Persistent=true" in timer
    assert "ExecStart=%h/prod/my-homelab/hosts/rtx4070/backup.sh" in service
    assert "open-webui-backup.timer" in (INFERENCE_HOST / "install.sh").read_text()


def test_etcd_backup_is_scheduled_and_catches_up():
    """Verify the etcd backup runs daily, catches up after downtime, and is installed."""
    timer = (INFERENCE_HOST / "systemd/etcd-backup.timer").read_text()
    service = (INFERENCE_HOST / "systemd/etcd-backup.service").read_text()

    assert "OnCalendar=*-*-* 04:45" in timer
    assert "Persistent=true" in timer
    assert "ExecStart=%h/prod/my-homelab/hosts/rtx4070/etcd-backup.sh" in service
    assert "etcd-backup.timer" in (INFERENCE_HOST / "install.sh").read_text()


def test_ai_grafana_dashboard_is_registered():
    """Verify the RTX 4070 Grafana dashboard ConfigMap is valid JSON and labeled."""
    import json

    dashboard_cm = load_documents(
        ROOT / "k8s/infrastructure/observability/monitoring/ai-dashboard.yaml"
    )[0]
    assert dashboard_cm["metadata"]["labels"]["grafana_dashboard"] == "1"
    payload = json.loads(dashboard_cm["data"]["home-lab-ai-inference.json"])
    assert payload["uid"] == "home-lab-ai-inference"
    assert len(payload["panels"]) >= 6
