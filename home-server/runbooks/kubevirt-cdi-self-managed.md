# Self-Managed KubeVirt/CDI

This runbook describes the target KubeVirt/CDI control plane for the future
plain Kubernetes migration.

The current cluster must not use this runbook as an apply procedure. It already
has Cozystack-managed KubeVirt/CDI. For the current cluster, keep using the live
Cozystack-managed control plane while new VM workloads use direct KubeVirt
manifests in the `vm` namespace.

## Why This Exists

The VM workload direction is already portable:

```text
DataVolume
VirtualMachine
Service
Secret
```

The remaining non-portable part is the virtualization control plane:

```text
Cozystack Package cozystack.kubevirt
Cozystack Package cozystack.kubevirt-cdi
```

The target is to install KubeVirt/CDI directly in a plain Kubernetes cluster and
make CDI scratch storage explicitly use Rook/Ceph:

```text
CDI.spec.config.scratchSpaceStorageClass: ceph-block
```

## Current Evidence

Checked on 2026-06-06:

```text
KubeVirt version: v1.6.3
CDI version:      v1.64.0
KubeVirt owner:   Cozystack Package cozystack.kubevirt
CDI owner:        Cozystack Package cozystack.kubevirt-cdi
CDI scratch:      effective replicated
```

## Future GitOps Skeleton

The future skeleton is here:

```text
home-server/gitops/virtualization/kubevirt-cdi-self-managed/
```

It is not referenced by the current root `home-server/kustomization.yaml`.
Keeping it unreferenced prevents accidental conflict with Cozystack ownership.

The skeleton uses upstream release manifests plus local CRs:

```text
kubevirt-operator.yaml from upstream KubeVirt release
kubevirt-cr.yaml       local desired KubeVirt config
cdi-operator.yaml      from upstream CDI release
cdi-cr.yaml            local desired CDI config
```

## Validation Commands

For a future cluster or disposable lab:

```bash
kubectl kustomize home-server/gitops/virtualization/kubevirt-cdi-self-managed
kubectl apply -k home-server/gitops/virtualization/kubevirt-cdi-self-managed
kubectl -n kubevirt wait kv kubevirt --for condition=Available --timeout=10m
kubectl get cdi cdi -o custom-columns='NAME:.metadata.name,PHASE:.status.phase,SCRATCH:.spec.config.scratchSpaceStorageClass'
kubectl get cdiconfig config -o custom-columns='NAME:.metadata.name,STATUS_SCRATCH:.status.scratchSpaceStorageClass'
```

Expected target:

```text
KubeVirt: Available
CDI: Deployed
CDI spec scratchSpaceStorageClass: ceph-block
CDIConfig status scratchSpaceStorageClass: ceph-block
```

## Cutover Rules

Do not cut over KubeVirt/CDI in the current cluster until:

1. Important VM disks are backed up or intentionally disposable.
2. Direct KubeVirt VM manifests are the only VM path in active use.
3. Rook/Ceph is production-ready or the target test cluster is disposable.
4. CDI import into `ceph-block` succeeds.
5. CDI scratch PVCs are verified on `ceph-block`.
6. There is a rollback plan to restore the Cozystack-managed control plane or
   rebuild VMs from Git and Garage images.

## Cleanup After Migration

After the future plain cluster is running and VMs are recreated:

1. Retire Cozystack `Package cozystack.kubevirt`.
2. Retire Cozystack `Package cozystack.kubevirt-cdi`.
3. Remove `cozy-kubevirt` and `cozy-kubevirt-cdi` assumptions from docs.
4. Remove `tenant-root` monitoring coupling from KubeVirt configuration.
5. Keep VM workloads in the `vm` namespace.

