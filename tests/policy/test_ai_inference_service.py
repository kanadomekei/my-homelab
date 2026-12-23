from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
LITELLM = ROOT / "k8s/control-plane/services/ai/litellm"
INFERENCE_HOST = ROOT / "dev/inference-host/rtx4070"


def load_documents(path: Path):
    """Load all non-empty YAML documents from a file."""
    with path.open() as stream:
        return [document for document in yaml.safe_load_all(stream) if document]


def test_litellm_flux_kustomization_is_registered():
    """Verify litellm-service is wired into control-plane Flux Kustomizations."""
    documents = load_documents(ROOT / "k8s/control-plane/flux-kustomizations.yaml")
    matches = [
        document
        for document in documents
        if document.get("kind") == "Kustomization"
        and document.get("metadata", {}).get("name") == "litellm-service"
    ]
    assert len(matches) == 1
    spec = matches[0]["spec"]
    assert spec["path"] == "./k8s/control-plane/services/ai/litellm"
    assert spec["prune"] is True
    assert spec["suspend"] is False


def test_litellm_secrets_and_image_follow_platform_policy():
    """Verify LiteLLM secrets come from Vault and its container image is digest-pinned."""
    external_secret = load_documents(LITELLM / "externalsecret.yaml")[0]
    deployment = load_documents(LITELLM / "deployment.yaml")[0]

    assert external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert {
        item["remoteRef"]["key"] for item in external_secret["spec"]["data"]
    } == {"litellm/config"}
    assert {
        item["secretKey"] for item in external_secret["spec"]["data"]
    } == {"master-key", "salt-key", "db-password", "rtx4070-api-key"}

    container = deployment["spec"]["template"]["spec"]["containers"][0]
    assert "@sha256:" in container["image"]
    env_by_name = {item["name"]: item for item in container["env"]}
    assert env_by_name["LITELLM_MASTER_KEY"]["valueFrom"]["secretKeyRef"] == {
        "name": "litellm-secrets",
        "key": "master-key",
    }
    assert env_by_name["LITELLM_SALT_KEY"]["valueFrom"]["secretKeyRef"] == {
        "name": "litellm-secrets",
        "key": "salt-key",
    }
    assert env_by_name["RTX4070_API_KEY"]["valueFrom"]["secretKeyRef"] == {
        "name": "litellm-secrets",
        "key": "rtx4070-api-key",
    }
    assert env_by_name["POSTGRES_PASSWORD"]["valueFrom"]["secretKeyRef"] == {
        "name": "litellm-secrets",
        "key": "db-password",
    }
    assert (
        env_by_name["DATABASE_URL"]["value"]
        == "postgresql://litellm:$(POSTGRES_PASSWORD)@litellm-postgres.ai-system.svc.cluster.local:5432/litellm"
    )
    assert env_by_name["PROMETHEUS_METRICS_PORT"]["value"] == "4001"


def test_litellm_database_and_monitoring_follow_cluster_standards():
    """Verify internal PostgreSQL uses ceph-block and ServiceMonitors match kube-prometheus-stack."""
    database_docs = load_documents(LITELLM / "database.yaml")
    statefulset = next(doc for doc in database_docs if doc["kind"] == "StatefulSet")
    monitors = load_documents(LITELLM / "servicemonitor.yaml")

    assert statefulset["metadata"]["name"] == "litellm-postgres"
    assert statefulset["metadata"]["namespace"] == "ai-system"
    pg_container = statefulset["spec"]["template"]["spec"]["containers"][0]
    assert "@sha256:" in pg_container["image"]
    vct = statefulset["spec"]["volumeClaimTemplates"][0]["spec"]
    assert vct["storageClassName"] == "ceph-block"

    monitor_names = {monitor["metadata"]["name"] for monitor in monitors}
    assert monitor_names == {"litellm", "gpu-exporter-rtx4070"}
    for monitor in monitors:
        assert monitor["metadata"]["labels"]["release"] == "kube-prometheus-stack"


def test_rtx4070_bridge_uses_selectorless_services_and_endpointslices():
    """Verify the RTX 4070 bridge exposes selector-less Services with matching EndpointSlices."""
    documents = load_documents(LITELLM / "rtx4070-bridge.yaml")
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

    assert set(services) == {"llm-rtx4070", "gpu-exporter-rtx4070", "llama-swap-ui"}
    assert set(slices) == {"llm-rtx4070", "gpu-exporter-rtx4070", "llama-swap-ui"}

    for name, service in services.items():
        assert "selector" not in service["spec"]
        endpoint_slice = slices[name]
        assert endpoint_slice["addressType"] == "IPv4"
        assert endpoint_slice["endpoints"][0]["addresses"] == ["192.168.11.16"]

    assert slices["llm-rtx4070"]["ports"][0]["port"] == 8080
    assert slices["gpu-exporter-rtx4070"]["ports"][0]["port"] == 9835
    assert slices["llama-swap-ui"]["ports"][0]["port"] == 8090


def test_ubuntu_inference_host_compose_is_pinned_and_self_contained():
    """Verify the PC stack pins digests, limits exposure, and uses CDI for the GPU."""
    compose = load_documents(INFERENCE_HOST / "docker-compose.yaml")[0]
    services = compose["services"]

    assert set(services) == {
        "llama-swap",
        "open-webui",
        "searxng",
        "nvidia-gpu-exporter",
    }
    for service in services.values():
        assert "@sha256:" in service["image"]

    assert services["llama-swap"]["ports"] == ["0.0.0.0:8080:8080"]
    assert services["open-webui"]["ports"] == ["127.0.0.1:3000:8080"]
    assert "ports" not in services["searxng"]
    assert services["nvidia-gpu-exporter"]["ports"] == ["0.0.0.0:9835:9835"]

    for name in ("llama-swap", "nvidia-gpu-exporter"):
        assert services[name]["devices"] == ["nvidia.com/gpu=all"]


def test_ubuntu_inference_host_llama_swap_requires_key_and_defines_roles():
    """Verify llama-swap needs an API key from the environment and maps each role once."""
    config = load_documents(INFERENCE_HOST / "config.yaml")[0]

    assert config["apiKeys"] == ["${env.INFERENCE_API_KEY}"]
    aliases = [
        alias
        for model in config["models"].values()
        for alias in model.get("aliases", [])
    ]
    assert sorted(aliases) == ["chat", "code", "embed"]


def test_open_webui_uses_vault_secrets_litellm_and_ceph_storage():
    """Verify Open WebUI connects to in-cluster LiteLLM with Vault secrets and ceph-block PVC."""
    open_webui = ROOT / "k8s/resources/apps/production/open-webui"
    external_secret = load_documents(open_webui / "externalsecret.yaml")[0]
    pvc = load_documents(open_webui / "pvc.yaml")[0]
    deployment = load_documents(open_webui / "deployment.yaml")[0]

    assert external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert {
        item["remoteRef"]["key"] for item in external_secret["spec"]["data"]
    } == {"open-webui/config"}
    assert pvc["spec"]["storageClassName"] == "ceph-block"

    container = deployment["spec"]["template"]["spec"]["containers"][0]
    assert "@sha256:" in container["image"]
    env_by_name = {item["name"]: item for item in container["env"]}
    assert env_by_name["OPENAI_API_BASE_URL"]["value"] == (
        "http://litellm.ai-system.svc.cluster.local:4000/v1"
    )
    assert env_by_name["RAG_EMBEDDING_MODEL"]["value"] == "qwen3-embedding-0.6b"
    assert env_by_name["ENABLE_WEB_SEARCH"]["value"] == "true"
    assert env_by_name["WEB_SEARCH_ENGINE"]["value"] == "searxng"
    assert env_by_name["SEARXNG_QUERY_URL"]["value"] == (
        "http://searxng.open-webui.svc.cluster.local:8080/search?q=<query>"
    )
    assert env_by_name["OPENAI_API_KEY"]["valueFrom"]["secretKeyRef"] == {
        "name": "open-webui-secrets",
        "key": "openai-api-key",
    }

    searxng_docs = load_documents(open_webui / "searxng.yaml")
    searxng_deploy = next(doc for doc in searxng_docs if doc["kind"] == "Deployment")
    searxng_svc = next(doc for doc in searxng_docs if doc["kind"] == "Service")
    searxng_container = searxng_deploy["spec"]["template"]["spec"]["containers"][0]
    assert "@sha256:" in searxng_container["image"]
    assert searxng_svc["spec"]["type"] == "ClusterIP"


def test_ai_grafana_dashboard_is_registered():
    """Verify the RTX 4070 and LiteLLM Grafana dashboard ConfigMap is valid JSON and labeled."""
    import json

    dashboard_cm = load_documents(
        ROOT / "k8s/infrastructure/observability/monitoring/ai-dashboard.yaml"
    )[0]
    assert dashboard_cm["metadata"]["labels"]["grafana_dashboard"] == "1"
    payload = json.loads(dashboard_cm["data"]["home-lab-ai-inference.json"])
    assert payload["uid"] == "home-lab-ai-inference"
    assert len(payload["panels"]) >= 6
