# Kite

Kite is the Kubernetes dashboard.

## Access

```text
https://kite.internal.kanadome.com
```

## Check

```bash
kubectl -n kite get pods,pvc
```

Kite persistence should use `ceph-block`.
