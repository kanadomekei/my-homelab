# RTX 4070 Inference Bridge

A selector-less `Service` + `EndpointSlice` pair in namespace `ai-system` that
points at the Ubuntu RTX 4070 PC (`192.168.11.16`). The LLM service itself runs
on that PC, only for programs there; see `docs/reference/local-llm.md`.

| Service | Port | Use |
| --- | --- | --- |
| `gpu-exporter-rtx4070` | 9835 | GPU metrics, scraped by Prometheus |

Prometheus scrapes the exporter through `additionalScrapeConfigs` in
`k8s/platform/monitoring/helmrelease.yaml`. A
`ServiceMonitor` does not find it, because it looks up `Endpoints` and this
bridge only has an `EndpointSlice`.
