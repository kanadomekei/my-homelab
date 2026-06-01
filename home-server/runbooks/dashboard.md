# Dashboard Runbook

## URL

```text
https://dashboard.192.168.11.240.sslip.io/
```

Tailscale:

```text
https://cozystack-dashboard.taild5011b.ts.net/
```

## Check Ingress

```bash
kubectl get svc -n tenant-root root-ingress-controller -o wide
kubectl get ingress -A -o wide
```

Expected:

- `root-ingress-controller` has `EXTERNAL-IP` `192.168.11.240`.
- `dashboard-web-ingress` host is `dashboard.192.168.11.240.sslip.io`.
- `cozystack-dashboard-tailscale` has address `cozystack-dashboard.taild5011b.ts.net`.

## Check Tailscale Access

```bash
kubectl get pods -n tailscale -o wide
kubectl get ingress -n cozy-dashboard cozystack-dashboard-tailscale -o wide
curl -I https://cozystack-dashboard.taild5011b.ts.net/
```

Expected HTTP response:

```text
HTTP/2 302
location: /oauth2/sign_in
```

## Login Token

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d
```

Do not store the token in Git.
