# Security Notes

## Do Not Commit

The following files contain sensitive material:

- `secrets.yaml`
- `secrets.encrypted.yaml`
- `talm.key`
- `talosconfig`
- `talosconfig.encrypted`
- `kubeconfig`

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

