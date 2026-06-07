# Operations

Run commands from `/home/kanadome/my-cozystack` unless otherwise noted.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig
```

## Cluster Health

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy
flux -n kube-system get helmrelease cilium
cilium status
kubectl -n rook-ceph get cephcluster rook-ceph
```

Expected:

- all nodes are `Ready`;
- Cilium, Cilium Envoy, and kube-proxy are ready on all three nodes;
- Flux-managed resources are `Ready=True`;
- Ceph reports `HEALTH_OK`.

## Ceph Health

```bash
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph status
kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph osd tree
kubectl get storageclass
```

Expected:

- `HEALTH_OK`
- 3 OSDs up/in
- `ceph-block` is available

## Vault Health

Vault uses manual unseal. After node or Pod restarts, check every Vault Pod:

```bash
kubectl -n vault get pods -o wide
kubectl -n vault exec vault-0 -- vault status
kubectl -n vault exec vault-1 -- vault status
kubectl -n vault exec vault-2 -- vault status
```

Use `../runbooks/vault-manual-unseal.md` when any Pod reports `Sealed true`.

## Virtualization Health

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n kubevirt get pods
kubectl -n cdi get cdi cdi
kubectl -n cdi get pods
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- KubeVirt is `Deployed`;
- KubeVirt conditions show `Available=True` and `Degraded=False`;
- every node has `extensions.talos.dev/kata-containers=3.26.0`;
- every node still advertises KubeVirt `kvm`, `tun`, and `vhost-net` devices.

## Serverless Health

```bash
kubectl -n knative-serving get pods
kubectl -n kourier-system get pods,svc
kubectl -n knative-serving get cm config-network -o jsonpath='{.data.ingress-class}{"\n"}'
kubectl -n knative-serving get cm config-domain -o jsonpath='{.data.knative\.kanadome\.com}{"\n"}'
flux -n flux-system get kustomizations knative-serving-crds knative-serving-core knative-kourier
```

Expected:

- all Knative Serving and Kourier Pods are ready;
- `Service/kourier` is `ClusterIP`;
- the default ingress class is `kourier.ingress.networking.knative.dev`;
- `knative.kanadome.com` is present in `config-domain`;
- all Knative Flux Kustomizations are `Ready=True`.

Cloudflare Tunnel routes `*.knative.kanadome.com` to Kourier. HTTP reaches
Knative routes through the tunnel; HTTPS needs Cloudflare edge certificate
coverage for the nested wildcard.

## WebAssembly Health

```bash
flux -n wasmcloud get helmrelease wasmcloud
kubectl -n wasmcloud get pods,svc
kubectl api-resources | grep wasmcloud
```

Expected:

- the wasmCloud HelmRelease is `Ready=True`;
- NATS, the runtime operator, and default host Pods are ready;
- wasmCloud CRDs are registered.

Dashboard checks:

```bash
kubectl -n wasmcloud port-forward svc/wasmcloud-dashboard 3030:3030
kubectl -n wasmcloud port-forward svc/nats 4223:4223
```

Open `http://localhost:3030` from a browser on the same machine. The dashboard
uses the NATS websocket listener on port `4223`; this listener is intended for
local port-forward access, not public exposure.

## Public Endpoint Health

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for every URL.

## Fixed Control Plane Address

Cilium is configured with `k8sServiceHost: 192.168.11.10`.
If the control-plane IP changes, update `gitops/network/cilium/helmrelease.yaml`
before reconciling Cilium.
