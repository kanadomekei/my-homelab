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

## Kata Containers And Cloud Hypervisor

Kata Containers with Cloud Hypervisor requires the Talos `kata-containers` system extension on every node.
This is not a Kubernetes-only change.

Current state:

```bash
talosctl -n 192.168.11.10 get extensions
```

The expected current result before node image work is no installed extensions.

Talos system extensions are activated by booting or upgrading nodes with a Talos image that includes the extension.
For this cluster, build a Talos Image Factory schematic that includes:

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

Then roll the Talos nodes one at a time with the generated installer image, verifying after each node:

```bash
talosctl -n <node-ip> get extensions
talosctl -n <node-ip> ls /dev/kvm
kubectl get nodes
```

The Kubernetes `RuntimeClass/kata` is managed by GitOps, but workloads using `runtimeClassName: kata` will only run after the Talos extension is installed on the target node.
