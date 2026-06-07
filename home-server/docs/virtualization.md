# Virtualization

## KubeVirt

KubeVirt is managed by Flux from vendored upstream manifests:

- KubeVirt `v1.8.3`
- Containerized Data Importer `v1.65.0`
- KubeVirt Manager `v1.5.4` bundled manifest

Check status:

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig

kubectl -n kubevirt get kubevirt kubevirt
kubectl -n kubevirt get pods
kubectl -n cdi get cdi cdi
kubectl -n cdi get pods
kubectl -n kubevirt-manager get pods,svc
```

The default VM storage class is `ceph-block`.
KubeVirt Manager is exposed at `https://kubevirt-manager.kanadome.com`.

## VM Disk Backup

Ceph RBD CSI snapshots are available through `VolumeSnapshotClass/ceph-block`,
and Velero has CSI support enabled. For now, take VM disk snapshot backups
manually and stop the VM first. This avoids relying on a crash-consistent
snapshot of a running guest filesystem.

A disposable stopped-VM drill has been tested:

- backup: `manual-kubevirt-vm-pvc-20260607131129`;
- restore: `manual-kubevirt-vm-pvc-20260607131129-restore`;
- Velero CSI snapshots: `1/1` completed;
- restored VM object: `restore-smoke`, stopped;
- restored PVC data check: `kubevirt-vm-pvc-ok`.

Stop a VM before the backup:

```bash
virtctl -n <vm-namespace> stop <vm-name>
kubectl -n <vm-namespace> wait vmi/<vm-name> --for=delete --timeout=5m
```

If `virtctl` is not available:

```bash
kubectl -n <vm-namespace> patch vm <vm-name> --type merge -p '{"spec":{"running":false}}'
```

Then run a Velero backup with `snapshotVolumes: true` and
`defaultVolumesToFsBackup: false` for the VM namespace. Restore into a separate
namespace first, inspect the PVCs, and only then start the restored VM.

For the full disposable test procedure, use
`../runbooks/velero-restore-drill.md`.

## Kata Containers And Cloud Hypervisor

Kata Containers with Cloud Hypervisor requires the Talos `kata-containers` system extension on every node.
This is not a Kubernetes-only change.

Current state:

```bash
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig

talosctl --nodes 192.168.11.10,192.168.11.3,192.168.11.11 get extensions
```

Expected: every node reports `kata-containers 3.26.0` and schematic
`3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298`.

Talos system extensions are activated by booting or upgrading nodes with a
Talos image that includes the extension. The schematic tracked for this cluster
includes:

```yaml
customization:
  systemExtensions:
    officialExtensions:
      - siderolabs/kata-containers
```

The schematic is tracked at `../bootstrap/plain-talos/kata-containers-schematic.yaml`.
The Image Factory schematic ID is:

```text
3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298
```

The Talos `v1.12.6` installer image for this cluster is:

```text
factory.talos.dev/metal-installer/3da7f440f279f4814fa73bdf83c84710a8e93c40a4a3cbba4d969f14afb96298:v1.12.6
```

The nodes were rolled one at a time with that generated installer image.
When repeating this operation, verify after each node:

```bash
talosctl -n <node-ip> get extensions
talosctl -n <node-ip> ls /dev/kvm
kubectl get nodes
```

The Kubernetes `RuntimeClass/kata` is managed by GitOps.

Smoke test:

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

Expected output includes `kata-smoke-ok`. The guest kernel seen in the last
smoke test was `6.18.5`.

## Updating Vendored Manifests

KubeVirt and CDI upstream manifests are vendored into Git so Flux can apply
them without fetching remote YAML at reconciliation time.

When updating, record the source version and regenerate these directories:

- `gitops/virtualization/kubevirt/operator`
- `gitops/virtualization/kubevirt/instance`
- `gitops/virtualization/cdi/operator`
- `gitops/virtualization/cdi/instance`
- `gitops/virtualization/kubevirt-manager`

After updating manifests:

```bash
kubectl kustomize home-server/gitops/virtualization/kubevirt/operator >/dev/null
kubectl kustomize home-server/gitops/virtualization/kubevirt/instance >/dev/null
kubectl kustomize home-server/gitops/virtualization/cdi/operator >/dev/null
kubectl kustomize home-server/gitops/virtualization/cdi/instance >/dev/null
kubectl kustomize home-server/gitops/virtualization/kubevirt-manager >/dev/null
```

Then reconcile and verify:

```bash
flux -n flux-system reconcile kustomization kubevirt-operator --with-source
flux -n flux-system reconcile kustomization cdi-operator --with-source
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n cdi get cdi cdi
```
