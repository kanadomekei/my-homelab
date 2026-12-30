# Virtualization

KubeVirt runs VMs and CDI prepares their disks. `kubevirt-manager` is the UI.

## The VM

`k8s/workloads/debian-12-lan` holds the only VM: its KubeVirt manifest, cloud-init
data, and the Service that gives it a LAN address.

```bash
ssh kanadome@192.168.11.240
virtctl -n vm-workloads console debian-12-lan   # when the network is broken
virtctl -n vm-workloads restart debian-12-lan
```

- The disk `debian-12-lan-root` is not in Git, so Flux never deletes it.
- cloud-init runs only on the first boot. Changing it does not change a VM that
  already exists.
- To stop the VM, set `runStrategy: Halted` in Git. Flux undoes `virtctl stop`.
- A change to the VM's hardware needs a restart to take effect.

Do not use `kubectl port-forward` to a VM Service: it connects to the Pod around
the VM, not to the VM. Use `virtctl port-forward`.

## Adding A VM

1. Copy `k8s/workloads/debian-12-lan`, and rename every object.
2. Create the disk from the image catalog (below) once with `kubectl apply`:

   ```yaml
   apiVersion: cdi.kubevirt.io/v1beta1
   kind: DataVolume
   metadata:
     name: <vm>-root
     namespace: vm-workloads
   spec:
     sourceRef: {kind: DataSource, name: debian-12-genericcloud-amd64, namespace: vm-images}
     storage:
       storageClassName: ceph-block
       volumeMode: Filesystem
       accessModes: [ReadWriteOnce]
       resources: {requests: {storage: 16Gi}}
   ```

3. Add a unit in `k8s/clusters/plain-talos/units/workloads.yaml`.

The weekly backup covers the whole `vm-workloads` namespace.

## Image Catalog

`k8s/platform/vm-catalog` imports Debian, Ubuntu and Fedora images and defines the
sizes `vm-standard-small`, `-medium` and `-large`. See its README for NixOS.

## Updating KubeVirt And CDI

The upstream manifests are copied into `k8s/platform/kubevirt-operator` and
`k8s/platform/cdi-operator`. Replace the file with the release file of the new
version, move one minor version at a time, and read the diff. After the merge:

```bash
kubectl -n kubevirt get kubevirt kubevirt   # Deployed
kubectl -n cdi get cdi cdi                  # Deployed
```
