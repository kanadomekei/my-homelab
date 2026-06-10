# Current State

Checked on 2026-06-09.

## Cluster

- Cluster name: `home-cloud`
- Platform: plain Talos Linux + Kubernetes
- Kubernetes: v1.34.3
- Talos: v1.12.6
- Cluster domain: `cluster.local`

| Node | Role | IP |
| --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` |
| `talos-1bf2c` | worker | `192.168.11.3` |
| `talos-e39bb` | worker | `192.168.11.11` |

## Networking

- CNI: Cilium
- kube-proxy: disabled in Talos
- Cilium kube-proxy replacement: enabled
- Cilium L2 announcements: enabled
- VM LAN LoadBalancer range: `192.168.11.240-192.168.11.249`
- Platform LAN LoadBalancer range: `192.168.11.230-192.168.11.239`
- Hubble: enabled
- Cilium HelmRelease: managed by Flux

## Storage

- Target storage: Rook/Ceph
- Default StorageClass: `ceph-block`
- OSD target: `/dev/nvme0n1p5` labeled `r-osd-data` on all three nodes
- Ceph status: `HEALTH_OK`
- OSDs: 3 up/in
- PGs: `active+clean`
- Ceph dashboard: exposed through Cloudflare Tunnel

## GitOps

- Flux manages the cluster from `platform/gitops/clusters/plain-talos`.
- The main reconciliation source is the `main` branch of this repository.
- GitOps is organized into three layers:
  - `infrastructure`: cluster-wide substrate such as networking, storage,
    security, backup, observability, serverless, and virtualization operators;
  - `control-plane`: self-service APIs, catalogs, platform UIs, Crossplane
    packages, and platform operators;
  - `resources`: actual VM, database, app, and virtual cluster requests.

## Security

- Vault is deployed in HA mode with integrated Raft storage on `ceph-block`.
- Vault uses manual unseal.
- External Secrets Operator reads application secrets from Vault.
- Current Vault-backed application secrets are documented in
  `reference/security.md`.

## Platform API

- Crossplane: `v2.3.1`
- Crossplane namespace: `crossplane-system`
- Crossplane HelmRelease: managed by Flux
- Crossview: `v4.4.0`
- Crossview namespace: `crossview`
- Crossview URL: `https://crossview.kanadome.com`
- CloudNativePG operator: `v1.29.1`
- CloudNativePG namespace: `cnpg-system`
- CloudNativePG scope: cluster-wide
- Percona MySQL operator: `ps-operator` chart `1.1.0`
- Percona MySQL namespace: `percona-mysql-system`
- Percona MySQL scope: watches all namespaces for `DatabaseInstance`
  generated MySQL runtimes, with a small `mysql-smoke` workload for runtime
  validation
- PostgreSQL smoke cluster: `postgres-smoke/smoke-pg`, 1 instance, `1Gi` on
  `ceph-block`
- vCluster Platform: `v4.9.1`
- vCluster Platform namespace: `vcluster-platform`
- vCluster Platform URL: `https://vcluster.kanadome.com`
- Harbor chart: `1.19.0`
- Harbor app: `v2.15.0`
- Harbor namespace: `harbor`
- Harbor exposure: LAN-only Cilium `LoadBalancer`
- Harbor URL: `https://harbor.lan.kanadome.com`
- Harbor LAN IP: `192.168.11.230`
- Harbor TLS: cert-manager + Let's Encrypt DNS-01
- Harbor storage: `ceph-block`, registry PVC `20Gi`
- Development vCluster: `v0.34.1`
- Development vCluster namespace: `vcluster-dev`
- Development vCluster release: `dev-vcluster`, `5Gi` on `ceph-block`
- cert-manager: `v1.20.2`
- cert-manager namespace: `cert-manager`
- Kratix: `latest` release manifest, digest
  `sha256:4365eae6d6b93367cfbef7324b5f4b6663a1b22c69265bf3fa216307e2d2ef7a`
- Kratix namespace: `kratix-platform-system`
- Crossplane provider-kubernetes: `v1.2.1`
- Crossplane functions:
  - `function-go-templating` `v0.12.1`
  - `function-auto-ready` `v0.6.5`
- Preferred Crossplane platform API: `ComputeInstance` in
  `platform.kanadome.com/v1alpha1`
- Preferred ComputeInstance Composition: `standard-computeinstance`
- ComputeInstance storage supports new root PVC creation from the standard VM
  catalog or controlled attachment of an existing same-namespace root PVC
  through `spec.storage.existingRootPVC`.
- Standard ComputeInstance images: `debian-12`, `ubuntu-24.04`, `fedora-44`,
  and generated `nixos-26.05`.
- Generated ComputeInstance root disks support explicit
  `spec.storage.deletionPolicy: Delete | Retain`; existing root PVCs are always
  retained.
- ComputeInstance status exposes `rootPVC`, `diskDeletionPolicy`,
  `rootDiskSource`, `rootDiskManaged`, `rootDiskRetainedOnDelete`, `vmReady`,
  `sshReady`, `restartRequired`, `backupEnabled`, `backupSchedule`, and
  `backupRetention` for future UI/API use.
- Latest live disk lifecycle smoke verification: 2026-06-09. `Delete`,
  `Retain`, and `existingRootPVC` cases all passed on disposable Debian 12
  ComputeInstances.
- ComputeInstance cloud-init includes explicit `enp1s0` DHCP network data for
  standard cloud images and the generated NixOS image.
- The older VM request API has been removed; VM workloads use
  `ComputeInstance` only.
- Persistent VM requests:
  - `vm-workloads/debian-12-lan`

## Observability And UI

- Prometheus, Alertmanager, Grafana, kube-state-metrics, and node-exporter are
  installed through kube-prometheus-stack in the `monitoring` namespace.
- Alert rules cover Flux, Velero, Vault sealed state, and Ceph health.
- Alertmanager currently uses a local `null` receiver until an external
  notification target is chosen.
- Kite is installed and exposed at `https://kite.kanadome.com`.
- Flux Operator Web UI is installed and exposed at `https://flux.kanadome.com`.
- Prometheus is exposed at `https://prometheus.kanadome.com`.
- Grafana is exposed at `https://grafana.kanadome.com`.
- Hubble UI is exposed at `https://hubble.kanadome.com`.
- Ceph dashboard is exposed at `https://ceph.kanadome.com`.

## Backup

- Velero is configured for Cloudflare R2 bucket `home-lab-backup`.
- Backup object prefix: `velero/plain-talos`.
- Velero is enabled after storing R2 S3 credentials in Vault.
- CSI snapshot controller is installed.
- `VolumeSnapshotClass/ceph-block` is the default snapshot class for Ceph RBD.
- Scheduled app-data backups use filesystem backup; VM PVC snapshots are manual
  and should be taken while the VM is stopped.

## WebAssembly

- wasmCloud runtime operator: `v2.2.0`
- wasmCloud namespace: `wasmcloud`
- wasmCloud host group: `default`, 3 replicas
- wasmCloud runtime gateway: disabled
- wasmCloud host HTTP service: `ClusterIP` port `80`

## Serverless

- Knative Serving: `v1.22.1`
- Knative net-kourier: `v1.22.1`
- Default Knative ingress class: `kourier.ingress.networking.knative.dev`
- Default Knative route domain: `knative.kanadome.com`
- Kourier gateway service type: `ClusterIP`
- `*.knative.kanadome.com` is routed through Cloudflare Tunnel to Kourier

## Virtualization

- KubeVirt: `v1.8.3`
- CDI: `v1.65.0`
- KubeVirt Manager: deployed from bundled upstream manifest
- KubeVirt Manager URL: `https://kubevirt-manager.kanadome.com`
- Kata Containers: installed on all nodes through the Talos `kata-containers` system extension
- Kata extension version: `3.26.0`
- `RuntimeClass/kata`: managed by GitOps
- Standard VM catalog: Debian 12 genericcloud image in `vm-images`
- First persistent VM request: `vm-workloads/debian-12-lan`
- First persistent VM SSH: `kanadome@<assigned vm-lan IP>`
