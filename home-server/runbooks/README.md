# Runbook Index

Run commands from `/home/kanadome/my-cozystack` unless a runbook says
otherwise.

- `status-check.md`: Quick cluster health checks.
- `dev-shell.md`: Nix development shell and required CLI tools.
- `access.md`: Current service URLs and credential retrieval commands.
- `branch-pr-workflow.md`: Branch naming, PR review, merge, and generated
  resource workflow rules.
- `gitops.md`: Flux sync and ownership.
- `argocd.md`: Argo CD access and app boundary.
- `dashboard.md`: Cozystack dashboard access.
- `storage.md`: LINSTOR pool and StorageClass checks.
- `rook-ceph-poc.md`: Non-destructive Rook/Ceph disposable PoC plan, success
  gates, cutover gate script, and cleanup rules.
- `kubevirt-cdi-self-managed.md`: Future self-managed KubeVirt/CDI control
  plane for the plain Kubernetes migration.
- `velero-r2.md`: Backup status and manual backup.
- `garage.md`: Garage object storage for Kairos images, internal-only import,
  image promotion/pruning, and the K8s build PoC direction.
- `secrets.md`: SOPS + age usage.
- `knative.md`: Knative status and smoke test.
- `lgtm-stack.md`: LGTM stack access and notes.
- `beyla.md`: Beyla status and dashboard.
- `kite.md`: Kite dashboard status and access.
- `crossplane.md`: Crossplane status and providers.
- `kairos-kubevirt-vm.md`: Kairos immutable VM PoC, direct KubeVirt template,
  first-boot normalization, image promotion/pruning, and image import network
  policy.
- `cloudflare-tunnel.md`: Public ingress through Cloudflare Tunnel and Traefik.
- `home-resource-generation.md`: Generate and delete VM manifests through
  GitHub Actions and pull requests, including post-delete live resource cleanup.
