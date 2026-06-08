# GitOps Change Management

Use this before changing cluster-critical components such as Cilium, Rook/Ceph,
Vault, KubeVirt, Velero, Flux, and Cloudflare Tunnel.

```bash
cd /home/kanadome/my-cozystack
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
```

## Preferred Flow

1. Create a branch.
2. Make the manifest or docs change.
3. Render and validate locally.
4. Review the diff.
5. Open a PR.
6. Merge after review.
7. Reconcile Flux and check health.

The current homelab can still push to `main` for urgent fixes, but planned
changes should use PRs.

## Local Validation

Run the offline preflight before opening a PR:

```bash
nix develop -c home-server/scripts/gitops-preflight.sh offline
```

Run the live preflight before merging or applying risky changes when the
cluster is reachable:

```bash
nix develop -c home-server/scripts/gitops-preflight.sh live
```

The live preflight includes server dry-run, ExternalSecret readiness checks,
and `flux diff kustomization flux-system`.

The individual commands are:

```bash
git diff --check
kubectl kustomize home-server/clusters/plain-talos >/tmp/plain-talos-rendered.yaml
nix develop -c python home-server/scripts/validate-gitops-policy.py /tmp/plain-talos-rendered.yaml
nix develop -c python -m py_compile home-server/scripts/*.py
nix develop -c python home-server/scripts/restore-drill-status.py --offline
nix develop -c python home-server/scripts/vault-material-status.py --ci
kubectl apply --dry-run=server -f /tmp/plain-talos-rendered.yaml
```

For one layer:

```bash
kubectl kustomize home-server/gitops/infrastructure >/tmp/infrastructure-rendered.yaml
kubectl kustomize home-server/gitops/platform >/tmp/platform-rendered.yaml
kubectl kustomize home-server/gitops/workloads >/tmp/workloads-rendered.yaml
```

For a single component:

```bash
kubectl kustomize home-server/gitops/infrastructure/backup/velero >/tmp/velero-rendered.yaml
kubectl apply --dry-run=server -f /tmp/velero-rendered.yaml
```

If a namespace is newly introduced, server dry-run may need the namespace to
exist first. Create the namespace with `kubectl create namespace --dry-run` or
validate the root kustomization after Flux has created it.

## Flux Diff And Reconcile

Before applying a risky change:

```bash
nix develop -c home-server/scripts/gitops-preflight.sh live
```

After merge:

```bash
flux -n flux-system reconcile source git flux-system
flux -n flux-system reconcile kustomization flux-system --with-source
```

For a HelmRelease:

```bash
flux -n <namespace> reconcile helmrelease <name> --with-source
flux -n <namespace> get helmrelease <name>
kubectl -n <namespace> get pods
```

## Suspend And Resume

Use suspend for maintenance windows or when a controller would fight a manual
recovery.

```bash
flux -n <namespace> suspend helmrelease <name>
flux -n <namespace> resume helmrelease <name>
```

Examples that deserve caution:

- `kube-system/cilium`
- `rook-ceph/rook-ceph`
- `rook-ceph/rook-ceph-cluster`
- `vault/vault`
- `kubevirt/kubevirt`
- `velero/velero`

Do not leave critical resources suspended after maintenance. Record why a
resource was suspended and when it was resumed.

## Secret Dependency Check

Before enabling a HelmRelease that depends on ESO:

```bash
kubectl -n <namespace> get externalsecret
kubectl -n <namespace> wait externalsecret/<name> --for=condition=Ready --timeout=2m
kubectl -n <namespace> get secret <expected-secret>
```

This avoids failed installs caused by missing Vault-backed Secrets.

CI enforces the repository-visible part of this rule for HelmRelease
`values.credentials.existingSecret`: if a rendered HelmRelease references an
existing Secret there must be a matching ExternalSecret target in the same
namespace.

CI also enforces `spec.suspend: false` for critical HelmReleases and Flux
Kustomizations that manage Cilium, Rook/Ceph, Vault, Velero, KubeVirt/CDI, and
Knative/Kourier. Use explicit suspend/resume commands during maintenance rather
than committing a long-lived suspended state.

CI also compiles repository Python scripts and validates
`restore-drill-evidence.json` offline so broken restore evidence updates fail
before merge. Live Velero Backup/Restore checks still require running
`home-server/scripts/restore-drill-status.py` against the cluster.

CI also validates Vault recovery material handling in repository-safe mode:
`.local/vault-init.json` and `.local/vault-snapshots/` must be ignored by Git
and must not be tracked. The full local check additionally verifies local file
presence and restrictive permissions.

## Critical Change Checklist

Use this extra checklist for Cilium, Rook/Ceph, Vault, KubeVirt, and Velero:

- confirm the resource is not already suspended;
- run `flux diff kustomization flux-system` before merge when the live cluster
  is reachable;
- confirm required ExternalSecrets are `Ready=True`;
- reconcile only the changed component first when possible;
- watch Pods and events for at least one controller interval after reconcile;
- record rollback or suspend commands in the PR.
