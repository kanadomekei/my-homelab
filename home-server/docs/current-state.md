# Current State

## Cluster

- Cluster name: `home-cloud`
- Platform: Talos Linux + Kubernetes + Cozystack
- Talos: `v1.12.6`
- Kubernetes: `v1.34.3`
- containerd: `2.1.6`
- Kernel: `6.18.18-talos`

## Nodes

| Node | IP | Role |
| --- | --- | --- |
| `talos-70c40` | `192.168.11.10` | control plane |
| `talos-1bf2c` | `192.168.11.3` | worker |
| `talos-e39bb` | `192.168.11.11` | worker |

All three nodes expose `/dev/kvm`, `/dev/vhost-net`, and `/dev/vhost-vsock`.

## Access

| Service | URL |
| --- | --- |
| Cozystack dashboard | `https://dashboard.192.168.11.240.sslip.io/` |
| Cozystack API | `https://api.192.168.11.240.sslip.io:443` |
| Argo CD over private Traefik | `https://argocd.internal.kanadome.com/` |
| Cozystack Grafana over private Traefik | `https://grafana.internal.kanadome.com/` |
| LGTM Grafana over private Traefik | `https://lgtm-grafana.internal.kanadome.com/` |
| Cozystack dashboard over private Traefik | `https://dashboard.internal.kanadome.com/` |
| Kite over private Traefik | `https://kite.internal.kanadome.com/` |
| Traefik dashboard over private Traefik | `https://traefik.internal.kanadome.com/dashboard/` |

## Storage

- Default StorageClass: `replicated`
- Local StorageClass: `local`
- LINSTOR pool: `data`
- Backing device: `/dev/disk/by-partlabel/r-linstor-data`
- Talos `EPHEMERAL` and LINSTOR backing partitions are separated.

## GitOps

- Flux syncs `ssh://git@github.com/kanadomekei/my-cozystack.git`, branch
  `main`, path `./home-server`.
- Argo CD manages tenant resources under `apps/`.
- SOPS + age is used for committed Kubernetes Secrets under `secrets/`.

## Platform Services

- Tailscale Kubernetes Operator
- Crossplane core
- Velero with Cloudflare R2
- Knative Serving, Eventing, and Kourier
- Cozystack Monitoring
- LGTM stack for evaluation/application observability
- Grafana Beyla eBPF application instrumentation
- Kite Kubernetes dashboard

## Deferred

- Kata Containers + Cloud Hypervisor
- 2.5Gbps private storage network migration
- Pixie was removed because it was unstable in this cluster.
