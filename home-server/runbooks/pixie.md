# Pixie

Pixie is an optional eBPF observability layer for live debugging Kubernetes
traffic, protocol latency, SQL queries, and service behavior without changing
application code.

## Ownership

Pixie is cluster-wide observability infrastructure and is managed by Flux, not
Argo CD.

Resources:

- Namespace: `pl`
- HelmRepository: `pl/pixie-operator`
- HelmRelease: `pl/pixie`
- Values: `home-server/config/pixie/values.yaml`
- Secret: `pl/pixie-deploy-key`

## Requirements

The current cluster satisfies the main Pixie requirements:

- Kubernetes: `v1.34.3`
- Talos kernel: `6.18.18-talos`
- Nodes: Linux, x86_64 Ryzen mini PCs

Pixie PEM pods need privileged access to install eBPF programs. Each PEM uses
`pemMemoryLimit`; this cluster starts with `1Gi` per node to keep memory use
reasonable on 16 GiB worker nodes.

## Enable Pixie

Create a deploy key in the Pixie Cloud admin UI, then store it as a SOPS
encrypted Secret:

```bash
cat > /tmp/pixie-deploy-key.yaml <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: pixie-deploy-key
  namespace: pl
type: Opaque
stringData:
  deploy-key: "REPLACE_WITH_PIXIE_DEPLOY_KEY"
EOF

sops --encrypt /tmp/pixie-deploy-key.yaml \
  > home-server/secrets/observability/pixie-deploy-key.enc.yaml
```

For hosted Pixie, `home-server/config/pixie/values.yaml` references this Secret
via `customDeployKeySecret: pixie-deploy-key`.

For self-hosted Pixie, deploy Pixie Cloud in namespace `plc` first, create the
deployment key from that self-hosted Pixie Cloud, then resume the HelmRelease.

```bash
kubectl patch helmrelease -n pl pixie \
  --type merge \
  --patch '{"spec":{"suspend":false}}'
```

For GitOps permanence, also change `spec.suspend` in
`home-server/gitops/cluster/pixie-helmrelease.yaml` to `false` and commit it.

## Verify

```bash
kubectl get pods -n pl
kubectl get pods -n px-operator
kubectl get pods -n olm
kubectl get helmrelease -n pl pixie
```

Pixie CLI verification, after installing and logging in to `px`:

```bash
export PX_CLOUD_ADDR=dev.withpixie.dev
px get viziers
px get pems
```
