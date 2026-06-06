# LGTM Stack

LGTM provides logs, metrics, traces, and Grafana dashboards.

## Access

```text
https://lgtm-grafana.internal.kanadome.com
```

## Check

```bash
kubectl -n observability get pods
kubectl -n observability get pvc
```

Persistent storage should use `ceph-block`.
