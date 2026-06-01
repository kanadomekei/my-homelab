# Dashboard Runbook

## URL

```text
https://dashboard.192.168.11.240.sslip.io/
```

## Check Ingress

```bash
kubectl get svc -n tenant-root root-ingress-controller -o wide
kubectl get ingress -A -o wide
```

Expected:

- `root-ingress-controller` has `EXTERNAL-IP` `192.168.11.240`.
- `dashboard-web-ingress` host is `dashboard.192.168.11.240.sslip.io`.

## Login Token

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d
```

Do not store the token in Git.

