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
| LGTM Grafana over private Traefik | `https://lgtm-grafana.internal.kanadome.com/` |
| Cozystack dashboard over private Traefik | `https://dashboard.internal.kanadome.com/` |
| Kite over private Traefik | `https://kite.internal.kanadome.com/` |
| Traefik dashboard over private Traefik | `https://traefik.internal.kanadome.com/dashboard/` |
| Home lab status over Cloudflare Tunnel | `https://home-lab.kanadome.com/` |
| Knative hello over Cloudflare Tunnel | `https://hello-knative-demo.kanadome.com/` |
| Kairos validation VM over Tailscale | `kairos-vm-01.taild5011b.ts.net` |
| Kairos image build runner | GitHub Actions ARC scale set `kairos-k8s` in Kubernetes |

## Storage

- Default StorageClass: `replicated`
- Local StorageClass: `local`
- Rook/Ceph PoC StorageClass: `ceph-block`
- LINSTOR pool: `data`
- Backing device: `/dev/disk/by-partlabel/r-linstor-data`
- Talos `EPHEMERAL` and LINSTOR backing partitions are separated.
- Rook/Ceph is currently a non-production PVC-backed PoC layered on LINSTOR.
  `ceph-block` passed PVC, CDI DataVolume, and KubeVirt VM smoke tests, but it
  is not the default StorageClass and does not retire LINSTOR yet.

## GitOps

- Flux syncs `ssh://git@github.com/kanadomekei/my-cozystack.git`, branch
  `main`, path `./home-server`.
- Argo CD manages tenant resources under `apps/`.
- SOPS + age is used for committed Kubernetes Secrets under `secrets/`.

## Platform Services

- Tailscale Kubernetes Operator
- Cloudflare Tunnel and Traefik for public ingress
- Traefik Tailscale service for private ingress
- Crossplane core
- Velero with Cloudflare R2
- Knative Serving, Eventing, and internal-only Kourier
- Self-managed LGTM stack for application and cluster observability
- Grafana Beyla eBPF application instrumentation
- Kite Kubernetes dashboard
- Garage-backed Kairos image catalog and internal DataVolume import path
- Direct KubeVirt Kairos VM management in the dedicated `vm` namespace

## Cozystack Retirement Status

- New app, ingress, VM, Garage, and observability work should use ordinary
  Kubernetes manifests instead of Cozystack app APIs.
- The Cozystack Monitoring CR has been removed from GitOps. The generated
  `tenant-root` Grafana, Alerta, VictoriaMetrics/VictoriaLogs Helm releases,
  workloads, and retained PVCs have also been removed from the live cluster.
- The Cozystack dashboard is still reachable at
  `https://dashboard.internal.kanadome.com/` and remains a separate retirement
  item.
- The current cluster still uses Cozystack/Talos and the `cozy.local` cluster
  DNS domain. Those assumptions are deferred to the future plain Talos cluster.

## Deferred

- Kata Containers + Cloud Hypervisor
- 2.5Gbps private storage network migration
- Pixie was removed because it was unstable in this cluster.
