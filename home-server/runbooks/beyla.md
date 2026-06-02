# Grafana Beyla

Beyla is installed by Flux in the `observability` namespace.

## Components

- Helm chart: `grafana/beyla`
- Chart version: `1.16.7`
- Beyla app version: `3.14.0`
- Mode: Kubernetes DaemonSet
- Preset: `application`

## Scope

Beyla is intentionally limited to application namespaces:

- `tenant-root`
- `knative-*`

This keeps eBPF overhead and metric cardinality controlled. Expand the
`discovery.instrument` list in `home-server/gitops/observability/beyla-values.yaml` when more
application namespaces should be auto-instrumented.

## Exports

- Prometheus metrics: `beyla` service, port `9090`, path `/metrics`
- Internal metrics: `beyla` service, port `6060`, path `/metrics`
- Traces: Tempo OTLP HTTP endpoint
  `http://lgtm-tempo-distributor.observability.svc.cozy.local:4318`

Metrics are exposed through both `ServiceMonitor` and `VMServiceScrape` so that
the existing monitoring stack can discover them.

## Status

```bash
kubectl get helmrelease -n observability beyla
kubectl get pods -n observability -l app.kubernetes.io/name=beyla
kubectl get svc -n observability beyla
kubectl get servicemonitor,vmservicescrape -n observability beyla
kubectl get grafanadashboard -n tenant-root beyla-application-observability
```

## Dashboard

The Cozystack Grafana dashboard is managed through Grafana Operator:

- Folder: `beyla`
- Dashboard: `Beyla / Application Observability`
- Datasource: `vm-shortterm`

Open Grafana from the Cozystack dashboard or the Tailscale Grafana URL, then
go to `Dashboards` -> `beyla` -> `Beyla / Application Observability`.

## Notes

Beyla uses eBPF and runs privileged. The `observability` namespace is labeled
with privileged Pod Security settings to allow the DaemonSet to start on Talos.
