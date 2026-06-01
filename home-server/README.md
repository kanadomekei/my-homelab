# Home Server Configuration

This folder contains the non-secret documentation and configuration snapshots for the `home-cloud` Cozystack cluster.

## Current State

- Cluster name: `home-cloud`
- Platform: Talos Linux + Kubernetes + Cozystack
- Talos: `v1.12.6`
- Kubernetes: `v1.34.3`
- Nodes:
  - `talos-70c40` / `192.168.11.10` / control plane
  - `talos-1bf2c` / `192.168.11.3` / worker
  - `talos-e39bb` / `192.168.11.11` / worker
- Dashboard: `https://dashboard.192.168.11.240.sslip.io/`
- Tailscale dashboard: `https://cozystack-dashboard.taild5011b.ts.net/`
- API endpoint published by Cozystack: `https://api.192.168.11.240.sslip.io:443`
- MetalLB pool: `192.168.11.240-192.168.11.250`
- Default StorageClass: `replicated`

## Folder Layout

- `config/talm/`: Talos/talm configuration snapshot.
- `config/cozystack/`: Cozystack, MetalLB, and LINSTOR Kubernetes manifests.
- `config/tailscale/`: Tailscale Kubernetes Operator exposed services.
- `docs/`: Architecture and operational notes.
- `runbooks/`: Step-by-step operational procedures.

## Sensitive Files

The following live files are intentionally not committed:

- `/home/kanadome/my-cozystack/secrets.yaml`
- `/home/kanadome/my-cozystack/secrets.encrypted.yaml`
- `/home/kanadome/my-cozystack/talm.key`
- `/home/kanadome/my-cozystack/talosconfig`
- `/home/kanadome/my-cozystack/talosconfig.encrypted`
- `/home/kanadome/my-cozystack/kubeconfig`
- `/home/kanadome/my-cozystack/.tailscale-oauth.env`

Do not paste API tokens or kubeconfig contents into these docs.
