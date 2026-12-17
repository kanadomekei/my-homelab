# LiteLLM Proxy Service

Flux-managed LLM Gateway for `home-cloud` in namespace `ai-system`.

Design baseline: `docs/design/ai/local-llm-inference.md`.

## Components

- `litellm-postgres`: internal PostgreSQL 17 StatefulSet (`ceph-block`, `5Gi`)
  storing virtual API keys, teams/projects, and spend logs (kept self-contained
  inside `control-plane/services` per `test_no_generated_resources.py`).
- `litellm-secrets`: Vault-backed `ExternalSecret` (`litellm/config`).
- `llm-rtx4070` / `gpu-exporter-rtx4070`: selector-less `Service` +
  `EndpointSlice` bridge pointing to the Ubuntu RTX 4070 host (`192.168.11.16`).
- `litellm`: LiteLLM Proxy Deployment serving OpenAI-compatible API and `/ui`
  on port `4000` and Prometheus metrics on port `4001`.
- `ServiceMonitor`: scrapes LiteLLM and `nvidia_gpu_exporter` into the existing
  `kube-prometheus-stack` Prometheus instance.

## Vault Secret Prerequisite

Before syncing `litellm-service`, store the required keys in Vault under
`secret/litellm/config` (where `rtx4070-api-key` matches `INFERENCE_API_KEY`
in `dev/inference-host/rtx4070/.env`; use hex for `db-password` so it requires
no URL escaping in `DATABASE_URL`):

```bash
kubectl -n vault exec -it vault-0 -- vault kv put secret/litellm/config \
  master-key="sk-$(openssl rand -hex 24)" \
  salt-key="sk-salt-$(openssl rand -hex 24)" \
  db-password="$(openssl rand -hex 24)" \
  rtx4070-api-key="<same-token-as-rtx4070-.env>"
```

Do not commit plaintext keys to Git.

## Cloudflare Tunnel + Access Exposure (Phase 3)

Expose `http://litellm.ai-system.svc.cluster.local:4000` via the existing
`Home-lab` Cloudflare Tunnel as `https://llm.kanadome.com`, protected by
Cloudflare Access with:

1. an interactive login policy for browser access to `/ui`;
2. a Service Auth policy (`CF-Access-Client-Id` / `CF-Access-Client-Secret`)
   for programmatic API clients (IDEs, CLI, scripts), in addition to LiteLLM
   virtual API keys (`Authorization: Bearer sk-...`).
