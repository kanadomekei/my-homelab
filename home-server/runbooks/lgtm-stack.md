# LGTM Stack

This cluster runs the Cozystack Monitoring application as the primary monitoring stack.
The optional LGTM stack is deployed separately in the `observability` namespace for
evaluation and application observability.

Components:

- Grafana: UI for LGTM datasources
- Loki: logs
- Tempo: traces
- Mimir: Prometheus-compatible metrics backend

Install or upgrade:

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update grafana
kubectl create namespace observability --dry-run=client -o yaml | kubectl apply -f -
helm upgrade --install lgtm grafana/lgtm-distributed \
  --version 3.0.1 \
  --namespace observability \
  --values home-server/config/lgtm/values.yaml
kubectl apply -f home-server/config/lgtm/grafana-tailscale-ingress.yaml
```

Access:

```text
https://lgtm-grafana.taild5011b.ts.net/
```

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
  `global.clusterDomain` must remain set in `home-server/config/lgtm/values.yaml`.
- Mimir overlaps with Cozystack's existing VictoriaMetrics-based monitoring.
  Avoid sending the same cluster metrics to both systems unless that is intentional.
