# RTX 4070 Inference Bridge

Selector-less `Service` + `EndpointSlice` pairs in namespace `ai-system` that
point at the Ubuntu RTX 4070 PC (`192.168.11.16`). The LLM service itself runs
on that PC, not in the cluster; see `docs/design/ai/local-llm-inference.md`.

| Service | Port | Use |
| --- | --- | --- |
| `llm-rtx4070` | 8080 | llama-swap API for cluster apps (API key required) |
| `gpu-exporter-rtx4070` | 9835 | GPU metrics, scraped by Prometheus |

Prometheus scrapes the exporter through `additionalScrapeConfigs` in
`k8s/infrastructure/observability/monitoring/helmrelease.yaml`. A
`ServiceMonitor` does not find it, because it looks up `Endpoints` and this
bridge only has an `EndpointSlice`.

No app uses `llm-rtx4070` yet. An app that does needs the key from
`INFERENCE_API_KEY` in `dev/inference-host/rtx4070/.env`, stored in Vault under
the app's own path.
