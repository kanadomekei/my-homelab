# VM Templates

These templates are examples for GitOps-managed Cozystack VMs.

They are intentionally not referenced from `../kustomization.yaml`. Copy them
or generate concrete manifests into `../generated/`, then include those generated
files from `../kustomization.yaml` through a pull request.

## Common Rules

All generated resources should include these labels:

```yaml
kanadome.com/managed-by: home-platform
kanadome.com/owner: <owner>
kanadome.com/purpose: <purpose>
kanadome.com/expires-at: <yyyy-mm-dd>
kanadome.com/exposure: <none|private-ssh|private-http|public-http>
```

Hostname rules:

- Public VM HTTP: `<name>.kanadome.com`
- Private VM HTTP: `<name>.internal.kanadome.com`
- Private SSH: Tailscale hostname only

Public exposure should always be reviewed before merge.

## Templates

| Template | Purpose |
| --- | --- |
| `vm-private-ssh.yaml` | Create a VM and expose SSH through a Tailscale LoadBalancer Service. |
| `vm-private-http.yaml` | Create a VM and expose HTTP privately through Traefik websecure. |
| `vm-public-http.yaml` | Create a VM and expose HTTP publicly through Cloudflare Tunnel and Traefik. |

