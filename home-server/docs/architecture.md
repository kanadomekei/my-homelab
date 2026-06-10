# Architecture

## Target Shape

```text
Talos Linux
  -> Kubernetes
  -> Flux
  -> Cilium
  -> Rook/Ceph
  -> Vault + External Secrets Operator
  -> Crossplane
  -> Apps, observability, and virtualization add-ons
```

This document describes the currently installed plain Kubernetes homelab.

## GitOps Layers

GitOps manifests are organized into three layers:

```text
infrastructure
  -> platform
    -> workloads
```

`infrastructure` contains the cluster substrate: Cilium, Cloudflare Tunnel,
Rook/Ceph, Vault, External Secrets Operator, cert-manager, Velero,
observability, Knative, KubeVirt, CDI, KubeVirt Manager, and Kata RuntimeClass.

`platform` contains the self-service and PaaS layer: Crossplane, Crossplane
packages, ComputeInstance API, VM catalogs, CloudNativePG, Percona MySQL
operator, DatabaseInstance, DatabaseBranch, vCluster Platform, Crossview, and
Kratix.

`workloads` contains the actual things used on the platform: ComputeInstances,
PostgreSQL clusters, apps, and development vClusters.

See `architecture/gitops-layout.md` for the ownership rules.

## Nodes

The cluster uses three physical nodes on `192.168.11.0/24`.

| Node | Role | IP | Install disk | Ceph OSD partition |
| --- | --- | --- | --- | --- |
| `talos-70c40` | control plane | `192.168.11.10` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-1bf2c` | worker | `192.168.11.3` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |
| `talos-e39bb` | worker | `192.168.11.11` | `/dev/nvme0n1` | `/dev/nvme0n1p5` |

## Storage

Rook/Ceph is the storage foundation. `ceph-block` should be the default
StorageClass for PVCs.

Object storage should come from Ceph RGW when needed.

## Network Access

Cilium provides pod networking with kube-proxy replacement enabled. Hubble is
enabled. Cilium LB IPAM and L2 announcements are the VM LAN exposure path, so
KubeVirt VM Services can use `type: LoadBalancer` with reserved LAN addresses.
Cilium talks to the Kubernetes API through Talos KubePrism at `localhost:7445`.

Public HTTP access is handled by Cloudflare Tunnel. The in-cluster cloudflared
Deployment is managed by GitOps, while DNS and tunnel ingress rules are managed
remotely in Cloudflare.

## Secret Management

Vault is deployed in HA mode with integrated Raft storage on `ceph-block`.
External Secrets Operator materializes selected application secrets from Vault
into Kubernetes Secrets.

Vault uses manual unseal.

## Platform API

Crossplane provides the control plane for future self-service platform
resources. It should define higher-level APIs for resources such as databases,
VM requests, and application environments, while Flux remains the GitOps
source-of-truth reconciler.

The first concrete API is `ComputeInstance`, backed by Crossplane,
provider-kubernetes, KubeVirt, CDI, Ceph, and Cilium L2 LoadBalancer IPAM.
Git stores user intent and platform configuration; Crossplane-generated
`VirtualMachine`, SSH `Service`, and cloud-init `Secret` resources are not
committed back to Git.
The older VM request API has been removed, so `ComputeInstance` is the only
supported VM platform API.

For databases, `DatabaseInstance` currently provides a durable PostgreSQL API
backed by CloudNativePG, while `DatabaseBranch` is the temporary schema-only
branch API for PR and preview workflows. Percona Operator for MySQL based on
Percona Server for MySQL is installed as the next MySQL runtime candidate, but
MySQL is not yet exposed through `DatabaseInstance`. Atlas validates migrations
in CI; it does not create branch databases.

## Serverless

Knative Serving provides serverless application primitives. Kourier is the
default Knative ingress implementation and is kept internal as a `ClusterIP`
Service. Public access should be added through Cloudflare Tunnel when a Knative
domain is needed. Knative routes use `knative.kanadome.com` by default.

## WebAssembly

wasmCloud runs WebAssembly workloads through the `runtime-operator` Helm chart.
The chart deploys NATS, the wasmCloud operator, CRDs, and a default host group.
The deprecated runtime gateway is disabled; HTTP traffic should be exposed
through workload-owned Kubernetes Services and Cloudflare Tunnel when needed.

## Virtualization

KubeVirt and CDI provide VM support. KubeVirt Manager provides a UI.

Kata Containers is available through the Talos `kata-containers` system
extension on every node and the GitOps-managed `RuntimeClass/kata`.
