# LGTM Stack

This cluster runs a self-managed LGTM stack in the `observability` namespace as
the primary replacement for the Cozystack Monitoring application.

Components:

- Grafana: UI for LGTM datasources
- Loki: logs
- Tempo: traces
- Mimir: Prometheus-compatible metrics backend

Flux install/upgrade status:

```bash
kubectl get helmrelease -n observability lgtm
kubectl get pods -n observability
```

Access:

```text
https://lgtm-grafana.internal.kanadome.com/
```

Username: `admin`

Get the Grafana admin password:

```bash
kubectl get secret -n observability lgtm-grafana \
  -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Notes:

- `grafana/lgtm-distributed` is an upstream deprecated umbrella chart. It is useful
  for evaluation, but long-term operation should move to individual Grafana, Loki,
  Tempo, and Mimir charts.
- This Talos/Cozystack cluster uses the Kubernetes DNS domain `cozy.local`, so
  `global.clusterDomain` must remain set in `home-server/gitops/observability/lgtm-values.yaml`.
- Cozystack Monitoring is retired from GitOps. If the retirement PR is merged
  and synced with pruning, the legacy `tenant-root` Grafana, Alerta, and
  VictoriaMetrics/VictoriaLogs resources are expected to be deleted.
- The current LGTM deployment is intentionally small. Mimir runs with one
  ingester and one store-gateway, so `mimir.mimir.structuredConfig` sets both
  ring replication factors to `1`. Without this, Mimir can return
  `too many unhealthy instances in the ring` for ordinary Prometheus queries.
