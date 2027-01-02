from pathlib import Path

import pytest

import yaml


ROOT = Path(__file__).resolve().parents[1]
BRIDGE = ROOT / "k8s/workloads/inference-bridge"
INFERENCE_HOST = ROOT / "hosts/rtx4070"


def load_documents(path: Path):
    """Load all non-empty YAML documents from a file."""
    with path.open() as stream:
        return [document for document in yaml.safe_load_all(stream) if document]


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

    assert set(services) == {"gpu-exporter-rtx4070"}
    assert set(slices) == {"gpu-exporter-rtx4070"}

    for name, service in services.items():
        assert "selector" not in service["spec"]
        endpoint_slice = slices[name]
        assert endpoint_slice["addressType"] == "IPv4"
        assert endpoint_slice["endpoints"][0]["addresses"] == ["192.168.11.16"]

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
        "open-webui",
        "searxng",
        "nvidia-gpu-exporter",
    }
    for service in services.values():
        assert "@sha256:" in service["Image"][0]
        # Tokens come from Podman secrets, never from the file.
        for variable in service.get("Environment", []):
            assert not variable.split("=")[0].endswith(("_KEY", "_SECRET"))

    assert services["open-webui"]["PublishPort"] == ["127.0.0.1:3000:8080"]
    assert "PublishPort" not in services["searxng"]
    assert services["nvidia-gpu-exporter"]["PublishPort"] == ["0.0.0.0:9835:9835"]

    assert services["nvidia-gpu-exporter"]["AddDevice"] == ["nvidia.com/gpu=all"]


def test_ubuntu_inference_host_chat_needs_no_embedding_model():
    """Verify Open WebUI hands over whole texts and asks only the engine on the PC."""
    settings = dict(
        variable.split("=", 1)
        for variable in load_quadlet(INFERENCE_HOST / "quadlet/open-webui.container")[
            "Environment"
        ]
    )

    assert settings["BYPASS_EMBEDDING_AND_RETRIEVAL"] == "true"
    assert settings["BYPASS_WEB_SEARCH_EMBEDDING_AND_RETRIEVAL"] == "true"
    assert settings["OPENAI_API_BASE_URL"].endswith(":8090/v1")
    assert settings["RAG_EMBEDDING_MODEL"] == ""


@pytest.mark.parametrize(
    ("name", "script"),
    [
        ("open-webui-backup", "backup.sh"),
        ("etcd-backup", "etcd-backup.sh"),
        ("vault-backup", "vault-backup.sh"),
        ("offsite-backup", "offsite-backup.sh"),
    ],
)
def test_backup_timer_catches_up_and_is_installed(name, script):
    """Verify each daily backup runs an existing script, catches up, and is installed."""
    timer = (INFERENCE_HOST / f"systemd/{name}.timer").read_text()
    service = (INFERENCE_HOST / f"systemd/{name}.service").read_text()

    assert "Persistent=true" in timer
    assert f"ExecStart=%h/prod/homelab/my-homelab/hosts/rtx4070/{script}" in service
    assert (INFERENCE_HOST / script).is_file()
    assert f"{name}.timer" in (INFERENCE_HOST / "install.sh").read_text()
