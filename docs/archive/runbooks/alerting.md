# Alerting

```bash
cd /home/kanadome/prod/my-homelab
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
```

## Stack Health

```bash
kubectl -n monitoring get pods,pvc
flux -n monitoring get helmrelease kube-prometheus-stack
kubectl -n monitoring get prometheus,alertmanager
```

Expected:

- Prometheus Operator, Prometheus, Alertmanager, Grafana, kube-state-metrics,
  and node-exporter Pods are running;
- Prometheus and Alertmanager PVCs are bound;
- the HelmRelease is `Ready=True`.

## Alert State

```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
```

Open `http://127.0.0.1:9090/alerts`.

For Alertmanager:

```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-alertmanager 9093:9093
```

Open `http://127.0.0.1:9093`.

## Target Checks

Use Prometheus UI or API and confirm these jobs are `up`:

```text
flux-system
velero
vault
rook-ceph-mgr
```

Quick API check:

```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
curl -s 'http://127.0.0.1:9090/api/v1/query?query=up' | jq '.data.result[] | {job: .metric.job, instance: .metric.instance, value: .value[1]}'
```

## Manual Checks Behind Alerts

Vault sealed:

```bash
for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby}"
done
```

Ceph health:

```bash
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph health detail
```

Velero failures:

```bash
kubectl -n velero get backup --sort-by=.metadata.creationTimestamp | tail -20
kubectl -n velero get restore --sort-by=.metadata.creationTimestamp | tail -20
```

Flux failures:

```bash
flux get all -A
```

## Known Gap

Alertmanager currently uses a `null` receiver. Alert state is visible, but no
external notification is sent yet. Add a real receiver after choosing the
notification destination.
