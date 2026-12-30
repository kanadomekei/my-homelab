# Observability

## Monitoring Stack

Prometheus, Alertmanager, Grafana, kube-state-metrics, and node-exporter are
installed with the `kube-prometheus-stack` Helm chart in the `monitoring`
namespace.

GitOps path:

```text
k8s/platform/monitoring
```

Prometheus retains seven days of metrics and stores data on a `20Gi`
`ceph-block` PVC. Alertmanager uses a `2Gi` `ceph-block` PVC. Grafana uses a
`5Gi` `ceph-block` PVC.

Prometheus and Grafana are exposed through the Home-lab Cloudflare Tunnel:

- `https://prometheus.kanadome.com`
- `https://grafana.kanadome.com`

Keep these hostnames behind Cloudflare Access. Prometheus exposes operational
metadata and query capability; Grafana exposes dashboards and data sources.

Grafana admin credentials are stored in Vault at
`secret/data/grafana/admin` and materialized by External Secrets Operator as
`monitoring/grafana-admin-credentials`. The HelmRelease uses that Secret
through `grafana.admin.existingSecret`.

Grafana datasources are provisioned by kube-prometheus-stack:

- `Prometheus`, default datasource, uid `prometheus`;
- `Alertmanager`, uid `alertmanager`.

Dashboards are loaded by the Grafana sidecar from ConfigMaps labeled
`grafana_dashboard=1`. The custom `Home Lab Platform` dashboard summarizes
Ceph, Flux, Velero, Vault, and node health. The kube-prometheus-stack default
Kubernetes dashboards remain enabled.

## Scrape Targets

The stack scrapes the default Kubernetes targets plus explicit home-lab targets:

- Flux controller Pods in `flux-system`;
- Velero metrics service at `velero.velero.svc:8085`;
- every Vault member at `vault-<n>.vault-internal.vault.svc:8200`;
- Ceph manager metrics at `rook-ceph-mgr.rook-ceph.svc:9283`.

Talos control-plane component scrapes for etcd, kube-controller-manager, and
kube-scheduler are disabled for now to avoid false-positive alerts until their
metrics endpoints are explicitly configured.

## Alerts

Own rules are in `additionalPrometheusRulesMap` of the HelmRelease. They cover client
certificates, Flux units, backup age, sealed Vault members, and Ceph. Look at them at
`https://prometheus.kanadome.com/alerts`, or run `status-check.sh daily`.

`Watchdog` always fires. It proves that alerting works.

**No alert is sent anywhere yet.** Alertmanager has only a `null` receiver until a
destination is chosen. A destination outside the home should also notice when
`Watchdog` stops, because a dead cluster cannot report itself.

## Vault Metrics

Vault metrics require both:

- listener telemetry with `unauthenticated_metrics_access = "true"`;
- top-level telemetry with `prometheus_retention_time = "30s"` and
  `disable_hostname = true`.

These are configured in `k8s/core/vault/helmrelease.yaml`.
Vault still uses manual unseal; metrics only provide visibility and alerting.
