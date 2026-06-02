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
- `config/crossplane/`: Crossplane Helm values.
- `config/velero/`: Velero backup settings for Cloudflare R2.
- `config/knative/`: Knative Serving, Eventing, and Kourier manifests.
- `config/beyla/`: Grafana Beyla eBPF auto-instrumentation values.
- `apps/`: Cozystack tenant applications managed by Argo CD.
- `secrets/`: SOPS-encrypted Kubernetes Secrets decrypted and applied by Flux.
- `gitops/`: Flux bootstrap/sync definitions and Argo CD infrastructure manifests.
- `docs/`: Architecture and operational notes.
- `runbooks/`: Step-by-step operational procedures.

## GitOps Ownership

Flux manages cluster infrastructure and shared platform resources:

- Cozystack platform and tenant modules
- Tailscale ingress resources
- Monitoring and LGTM Helm releases
- Grafana Beyla application auto-instrumentation
- Crossplane core installation
- Velero backup installation
- Knative Serving/Eventing installation
- Argo CD installation
- SOPS-encrypted Kubernetes Secrets under `secrets/`

Argo CD manages Cozystack tenant applications under `apps/`:

- `apps/vm/`
- `apps/databases/`
- `apps/storage/`
- `apps/networking/`

Do not manage the same Kubernetes object from both Flux and Argo CD. Persistent
resources such as VMs, VM disks, databases, and buckets should keep
`prune: false` unless deletion has been explicitly planned.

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
