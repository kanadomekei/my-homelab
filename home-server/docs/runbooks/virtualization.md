# Virtualization Operations

Run from the repository root.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig
```

## KubeVirt And CDI Health

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n kubevirt get pods
kubectl -n cdi get cdi cdi
kubectl -n cdi get pods
kubectl -n kubevirt-manager get pods,svc
```

Expected:

- KubeVirt is `Deployed`;
- CDI is available;
- KubeVirt Manager Pods are running.

## Kata Runtime Health

```bash
talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 get extensions
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- every node reports `kata-containers 3.26.0`;
- `RuntimeClass/kata` exists;
- every node advertises KubeVirt `kvm`, `tun`, and `vhost-net` devices.

## Kata Smoke Test

```bash
kubectl create namespace kata-smoke
kubectl -n kata-smoke apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: kata-smoke
spec:
  runtimeClassName: kata
  restartPolicy: Never
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: smoke
      image: busybox:1.36.1
      command: ["sh", "-c", "echo kata-smoke-ok; uname -a; sleep 10"]
      securityContext:
        allowPrivilegeEscalation: false
        runAsNonRoot: true
        runAsUser: 65532
        runAsGroup: 65532
        capabilities:
          drop: ["ALL"]
      resources:
        requests:
          cpu: 10m
          memory: 64Mi
EOF

kubectl -n kata-smoke wait pod/kata-smoke --for=condition=Ready --timeout=3m
kubectl -n kata-smoke logs kata-smoke
kubectl delete namespace kata-smoke --wait=true
```

Expected output includes `kata-smoke-ok`.

## VM Disk Snapshot Backup

Stop the VM first:

```bash
virtctl -n <vm-namespace> stop <vm-name>
kubectl -n <vm-namespace> wait vmi/<vm-name> --for=delete --timeout=5m
```

If `virtctl` is not available:

```bash
kubectl -n <vm-namespace> patch vm <vm-name> --type merge -p '{"spec":{"running":false}}'
```

Then run a Velero backup with:

```yaml
snapshotVolumes: true
defaultVolumesToFsBackup: false
```

Restore into a separate namespace first, inspect the PVCs, and only then start
the restored VM. Use `velero-restore-drill.md` for the disposable stopped-VM
drill.

## Updating Vendored Manifests

KubeVirt and CDI upstream manifests are vendored into Git so Flux can apply
them without fetching remote YAML during reconciliation.

When updating, record the source version and regenerate these directories:

- `gitops/virtualization/kubevirt/operator`
- `gitops/virtualization/kubevirt/instance`
- `gitops/virtualization/cdi/operator`
- `gitops/virtualization/cdi/instance`
- `gitops/virtualization/kubevirt-manager`

Validate the rendered manifests:

```bash
kubectl kustomize home-server/gitops/virtualization/kubevirt/operator >/dev/null
kubectl kustomize home-server/gitops/virtualization/kubevirt/instance >/dev/null
kubectl kustomize home-server/gitops/virtualization/cdi/operator >/dev/null
kubectl kustomize home-server/gitops/virtualization/cdi/instance >/dev/null
kubectl kustomize home-server/gitops/virtualization/kubevirt-manager >/dev/null
```

Reconcile and verify:

```bash
flux -n flux-system reconcile kustomization kubevirt-operator --with-source
flux -n flux-system reconcile kustomization cdi-operator --with-source
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n cdi get cdi cdi
```
