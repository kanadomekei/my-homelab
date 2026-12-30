# Status Check

```bash
cd /home/kanadome/prod/my-homelab
export KUBECONFIG=.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=.local/plain-talos-rebuild/talosconfig
```

Use the scripted checks for routine operation:

```bash
dev/scripts/ops/status-check.sh daily
dev/scripts/ops/status-check.sh weekly
dev/scripts/ops/status-check.sh quarterly
```

The script exits non-zero on failed health checks. The sections below document
the underlying commands and expected values for manual follow-up.

## Kubernetes

```bash
kubectl get nodes -o wide
kubectl get pods -A --field-selector=status.phase!=Running
kubectl get events -A --sort-by=.lastTimestamp | tail -80
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy --ignore-not-found
flux get all -A
```

Expected:

- all nodes are `Ready`;
- no unexpected non-running Pods;
- Cilium and Cilium Envoy are `3/3`;
- kube-proxy is absent because Cilium kube-proxy replacement is enabled;
- Flux Kustomizations, HelmReleases, and sources are `Ready=True`.

## Rook/Ceph

```bash
kubectl -n rook-ceph get cephcluster rook-ceph
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
```

Expected:

- `HEALTH_OK`;
- 3 monitors in quorum;
- 3 OSDs up/in;
- PGs are `active+clean`.

## Vault

```bash
kubectl -n vault get pods
for pod in vault-0 vault-1 vault-2; do
  kubectl -n vault exec "$pod" -- vault status -format=json | jq "{pod:\"$pod\", sealed, standby, ha_enabled}"
done
```

Expected:

- all Vault Pods are `1/1 Running`;
- `sealed` is `false` for every Pod.

## etcd and Vault Backups

```bash
systemctl --user list-timers '*-backup.timer'
ls -lh ~/backups/etcd ~/backups/vault
```

Expected: the newest file in each is less than 48 hours old. See
`../reference/backup.md`.

## Velero

```bash
kubectl -n velero get pods
kubectl -n velero get backupstoragelocation
kubectl -n velero get schedules
kubectl -n velero get backup --sort-by=.metadata.creationTimestamp | tail -20
kubectl -n kube-system get deploy snapshot-controller
kubectl get volumesnapshotclass
```

Expected:

- Velero server is `1/1 Running`;
- `node-agent` is `3/3`;
- `BackupStorageLocation/r2` is `Available`;
- schedules are `Enabled` and match the production retention policy:
  - daily resource and app-data backups: `168h`;
  - weekly resource and app-data backups: `672h`;
  - monthly resource and app-data backups: `2160h`;
  - app-data schedules use filesystem backup;
  - resource schedules do not use filesystem backup;
  - all schedules write to `BackupStorageLocation/r2`;
- the latest scheduled backups are `Completed`.
- `snapshot-controller` is available;
- `VolumeSnapshotClass/ceph-block` exists.

## Monitoring

```bash
kubectl -n monitoring get pods,pvc
flux -n monitoring get helmrelease kube-prometheus-stack
kubectl -n monitoring get prometheus,alertmanager
```

Expected:

- monitoring Pods are running;
- PVCs are `Bound`;
- the HelmRelease is `Ready=True`;
- Prometheus and Alertmanager resources are available.

## Virtualization

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n cdi get cdi cdi
kubectl get ciliumloadbalancerippool vm-lan
kubectl get ciliuml2announcementpolicy vm-lan
kubectl -n vm-workloads get computeinstances.platform.kanadome.com -o wide
kubectl -n vm-workloads get vm,vmi,pvc,svc -o wide
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- KubeVirt is `Deployed`;
- CDI is available;
- `CiliumLoadBalancerIPPool/vm-lan` is not conflicting;
- `ComputeInstance/vm-workloads/debian-12-lan` is not waiting for the SSH key Secret;
- `ComputeInstance/vm-workloads/debian-12-lan` reports
  `rootPVC=debian-12-lan-root`, `diskDeletionPolicy=Retain`,
  `vmReady=true`, `sshReady=true`, `restartRequired=false`,
  `backupEnabled=true`, `backupSchedule=weekly`, and
  `backupRetention=672h`;
- the generated `VirtualMachine/vm-workloads/debian-12-lan` is Running and
  Ready;
- `Service/vm-workloads/debian-12-lan-ssh` has an external IP from
  `192.168.11.240-249`;
- every node has `KATA=3.26.0`;
- KubeVirt device plugins expose `kvm`, `tun`, and `vhost-net`.

## Platform API

```bash
flux -n crossplane-system get helmrelease crossplane
kubectl -n crossplane-system get deploy,pods
flux -n cnpg-system get helmrelease cloudnative-pg
kubectl -n cnpg-system get deploy,pods
kubectl -n postgres-smoke get clusters.postgresql.cnpg.io smoke-pg
kubectl -n postgres-smoke get pods,pvc,secret
flux -n crossview get helmrelease crossview
kubectl -n crossview get deploy,pods,svc,pvc
flux -n vcluster-platform get helmrelease vcluster-platform
kubectl -n vcluster-platform get deploy,pods,svc,pvc,externalsecret
flux -n cert-manager get helmrelease cert-manager
kubectl -n cert-manager get deploy,pods
kubectl -n kratix-platform-system get deploy,pods,certificate,issuer
kubectl get provider.pkg.crossplane.io provider-kubernetes
kubectl get function.pkg.crossplane.io function-go-templating function-auto-ready
kubectl get clusterproviderconfig.kubernetes.m.crossplane.io in-cluster
kubectl get xrd computeinstances.platform.kanadome.com
kubectl get composition.apiextensions.crossplane.io standard-computeinstance
kubectl api-resources --api-group=pkg.crossplane.io
kubectl api-resources --api-group=kubernetes.m.crossplane.io
kubectl api-resources --api-group=platform.kanadome.com
kubectl api-resources --api-group=postgresql.cnpg.io
kubectl api-resources --api-group=platform.kratix.io
```

Expected:

- the Crossplane HelmRelease is `Ready=True`;
- `Deployment/crossplane` is ready;
- `Deployment/crossplane-rbac-manager` is ready;
- `Deployment/cnpg-cloudnative-pg` is ready;
- `clusters.postgresql.cnpg.io/postgres-smoke/smoke-pg` is healthy;
- the smoke cluster PVC is bound;
- `Deployment/crossview` is ready;
- `Deployment/crossview-postgres` is ready;
- Crossview PVC is bound;
- `Deployment/loft` is ready;
- `PVC/loft-audit` is bound;
- `Deployment/cert-manager`, `Deployment/cert-manager-webhook`, and
  `Deployment/cert-manager-cainjector` are ready;
- `Deployment/kratix-platform-controller-manager` is ready;
- `Provider/provider-kubernetes` is healthy;
- `Function/function-go-templating` and `Function/function-auto-ready` are
  healthy;
- `ClusterProviderConfig/in-cluster` exists;
- `XRD/computeinstances.platform.kanadome.com` is established;
- `Composition/standard-computeinstance` exists;
- Crossplane package API resources are registered.
- provider-kubernetes namespaced API resources are registered.
- `platform.kanadome.com/v1alpha1` exposes `ComputeInstance`.
- CloudNativePG PostgreSQL API resources are registered.
- Kratix platform API resources are registered.

## Public Endpoints

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://flux.kanadome.com \
  https://prometheus.kanadome.com \
  https://grafana.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for public services or `302` when Cloudflare Access redirects
to authentication.

## Weekly Checks

Run the Velero restore drill at least monthly and after backup or storage
changes. Follow:

```bash
docs/runbooks/velero-restore-drill.md
```

Check Cloudflare Tunnel remote config and confirm there is no Traefik fallback:

```bash
nix develop -c cf r2 buckets lifecycle get home-lab-backup
nix develop -c cf tunnels list --tun-types cfd_tunnel --is-deleted=false
nix develop -c python dev/scripts/ops/cloudflare-inventory.py
```

Expected R2 lifecycle:

- incomplete multipart uploads are aborted after 7 days;
- objects under `velero/plain-talos/backups/` expire after 120 days;
- no expiration rule covers `velero/plain-talos/kopia/` (see
  `../reference/backup.md`, Retention).

Also confirm the latest `app-data-*` backup is `Completed`, not
`PartiallyFailed`, and that no repository maintenance job is failing:

```bash
nix develop -c velero backup get
kubectl -n velero get backuprepositories,jobs
```

Review Rook/Ceph capacity:

```bash
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph df
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph health detail
```

## Monthly Checks

Run and record these drills:

- namespace restore smoke test;
- CSI PVC snapshot smoke test;
- Vault Raft snapshot backup and restore tabletop.

Follow:

```bash
docs/runbooks/velero-restore-drill.md
```

Then verify the restore drill evidence ledger:

```bash
dev/scripts/ci/restore-drill-status.py
```

## Quarterly Checks

Run and record these larger drills:

- Kite PVC restore drill;
- KubeVirt VM PVC snapshot drill for the generated PVC behind
  `ComputeInstance/vm-workloads/debian-12-lan`, plus a disposable stopped-VM drill when
  validating restore mechanics separately;
- destructive rebuild tabletop.

For the destructive rebuild tabletop, verify:

```bash
dev/scripts/ops/status-check.sh quarterly
dev/scripts/ci/vault-material-status.py
test -f .local/plain-talos-rebuild/kube/kubeconfig
test -f .local/plain-talos-rebuild/talosconfig
test -f .local/vault-init.json
ls -lh .local/vault-snapshots
flux get all -A --status-selector ready=false
kubectl -n velero get backupstoragelocation r2
kubectl -n velero get schedule
```

For GitOps-managed namespaces, restore drills must exclude Flux and External
Secrets resources unless the drill is intentionally testing controller recovery.
See `docs/runbooks/velero-restore-drill.md`.
