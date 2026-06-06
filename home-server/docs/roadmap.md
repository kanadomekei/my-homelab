# Roadmap

## Short Term

1. Keep the plain Talos cluster stable.
2. Keep Rook/Ceph `HEALTH_OK`.
3. Rebuild GitOps around ordinary Kubernetes manifests.
4. Reintroduce application workloads one by one.

## Medium Term

1. Add self-managed KubeVirt/CDI.
2. Decide whether Kairos VM image builds stay in GitHub Actions or move fully
   inside Kubernetes.
3. Decide whether object storage is needed, then use Ceph RGW if it is.
4. Rebuild observability and alerting on top of the new cluster.

## Later

1. Evaluate Kata Containers / Cloud Hypervisor after base storage and networking
   are stable.
2. Add a GitOps-safe internal portal only after the resource model is settled.
