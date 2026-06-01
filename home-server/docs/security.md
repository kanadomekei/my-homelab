# Security Notes

## Do Not Commit

The following files contain sensitive material:

- `secrets.yaml`
- `secrets.encrypted.yaml`
- `talm.key`
- `talosconfig`
- `talosconfig.encrypted`
- `kubeconfig`
- `.tailscale-oauth.env`

The repository `.gitignore` excludes them.

## Tokens

Dashboard API tokens are Kubernetes service account tokens. Retrieve them only when needed:

```bash
kubectl get secret -n tenant-root tenant-root \
  -o jsonpath='{.data.token}' | base64 -d
```

Rotate tokens if they are pasted into an unsafe place.

## External Exposure

The dashboard is currently exposed on the LAN through MetalLB:

```text
192.168.11.240
```

This should be treated as LAN-accessible admin surface. Do not port-forward it from the router without adding a deliberate authentication and access policy.

## Tailscale Access

The dashboard is also exposed inside the tailnet through the Tailscale Kubernetes Operator:

```text
https://cozystack-dashboard.taild5011b.ts.net/
```

This is not a public internet endpoint. Access requires a device that is logged into the `taild5011b.ts.net` tailnet and allowed by the Tailscale ACL policy.

Operator credentials are stored locally in `.tailscale-oauth.env` and must not be committed. If an OAuth client secret or auth key is pasted into chat, logs, or another unsafe place, revoke it in the Tailscale admin console and create a replacement.
