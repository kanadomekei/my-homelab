# Kubernetes Kairos Image Build PoC

This directory contains non-applied PoC manifests for building Kairos qcow2
images inside Kubernetes.

The goal is to remove the long-term need for this external path:

```text
GitHub Actions
  -> https://garage.kanadome.com
  -> Garage
```

The preferred future path is:

```text
Kubernetes Job or pipeline
  -> AuroraBoot
  -> qcow2 + SHA256SUMS
  -> http://garage.garage.svc.cozy.local:3900
  -> Garage
```

## Current Status

This is a PoC template, not a GitOps-managed workload. Do not add this directory
to any Kustomization until the build isolation and runner placement are
reviewed.

The Job is privileged because AuroraBoot needs to build disk images with a
container runtime. Treat it as an operator-only task and do not expose it as a
general user workload.

## Prerequisites

- The `garage` namespace exists.
- The `garage/kairos-images-s3-credentials` Secret exists.
- The node selected for the build can run privileged pods.
- The repository can be cloned by the Job. If the repository becomes private,
  add a read-only deploy key or replace the clone step with a mounted source
  artifact.

## Test Command

Render and review first:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  apply --dry-run=server -f home-server/images/kairos/k8s-build/kairos-image-build-job.yaml
```

Run manually only for an explicit PoC:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  apply -f home-server/images/kairos/k8s-build/kairos-image-build-job.yaml
```

Watch:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  -n garage logs -f job/kairos-image-build-poc
```

Cleanup:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  -n garage delete job kairos-image-build-poc
```

