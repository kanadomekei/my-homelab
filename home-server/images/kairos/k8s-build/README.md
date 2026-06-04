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

The PoC was verified on 2026-06-04 with `ubuntu`
`24.04-v3.7.2-k8s-poc.2`. The Job built a qcow2 image inside Kubernetes and
uploaded both the image and `SHA256SUMS` to Garage through the internal Service:

```text
http://garage.garage.svc.cozy.local:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-poc.2/ubuntu-24.04-v3.7.2-k8s-poc.2.qcow2
sha256: 95bc793d58a2d40c4162a8e8c3d9676fef6c5b9ec2adfa9e954fe3f06f1d944b
size_bytes: 1520893952
```

The Job is privileged because AuroraBoot needs to build disk images with a
container runtime. Treat it as an operator-only task and do not expose it as a
general user workload.

## Prerequisites

- The `kairos-build` namespace exists with privileged PodSecurity enforcement.
- The `kairos-build/kairos-images-s3-credentials` Secret exists.
- The `kairos-build/github-read-token` Secret exists with a `token` key that
  can read this private repository.
- The node selected for the build can run privileged pods.
- The repository can be cloned by the Job. If the repository becomes private,
  add a read-only deploy key or replace the clone step with a mounted source
  artifact.

Create the namespace for a manual PoC:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  apply -f home-server/images/kairos/k8s-build/namespace.yaml
```

For the current PoC, copy the Garage S3 credential Secret from `garage` into
`kairos-build` before running the Job. Do this only as an operator action:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  get secret kairos-images-s3-credentials -n garage -o yaml \
  | sed 's/namespace: garage/namespace: kairos-build/' \
  | kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig apply -f -
```

Create the GitHub read token Secret separately. Prefer a fine-grained
read-only token or deploy-key-backed replacement for real use:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  -n kairos-build create secret generic github-read-token \
  --from-literal=token=<read-token>
```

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
  -n kairos-build logs -f job/kairos-image-build-poc
```

Cleanup:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  -n kairos-build delete job kairos-image-build-poc
```

For one-off PoC runs, delete the namespace after recording the result so the
GitHub token Secret and copied Garage credentials do not remain in the cluster:

```bash
kubectl --kubeconfig /home/kanadome/my-cozystack/kubeconfig \
  delete namespace kairos-build
```
