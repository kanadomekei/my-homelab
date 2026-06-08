# Operations

Run commands from `/home/kanadome/my-cozystack` unless otherwise noted.

This file is the quick command map for routine checks. Use the runbooks for
repeatable procedures, evidence collection, or changes that may affect live
services.

```bash
export KUBECONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/kube/kubeconfig
export TALOSCONFIG=/home/kanadome/my-cozystack/.local/plain-talos-rebuild/talosconfig
```

## Procedure Map

| Need | Runbook |
| --- | --- |
| Daily, weekly, monthly, or quarterly health check | `runbooks/status-check.md` |
| GitOps validation, diff, reconcile, suspend, or resume | `runbooks/gitops-change-management.md` |
| Vault unseal, Vault-backed secret update, or Vault restore | `runbooks/vault-manual-unseal.md` |
| Velero restore drill, CSI snapshot drill, or VM PVC snapshot drill | `runbooks/velero-restore-drill.md` |
| Alert rule or Alertmanager check | `runbooks/alerting.md` |
| Cloudflare Tunnel, Access, or public endpoint inventory | `runbooks/cloudflare-access-inventory.md` |
| Cilium LB IPAM + L2 VM exposure operation or rollback | `runbooks/cilium-lb-ipam-l2.md` |
| KubeVirt, CDI, Kata, VM snapshot, or vendored manifest operation | `runbooks/virtualization.md` |
| Full Talos/Kubernetes rebuild | `runbooks/plain-k8s-destructive-rebuild.md` |

## Cluster Health

```bash
kubectl get nodes -o wide
kubectl -n kube-system get ds cilium cilium-envoy kube-proxy --ignore-not-found
flux -n kube-system get helmrelease cilium
cilium status
kubectl -n rook-ceph get cephcluster rook-ceph
```

Expected:

- all nodes are `Ready`;
- Cilium and Cilium Envoy are ready on all three nodes;
- kube-proxy is absent because Cilium kube-proxy replacement is enabled;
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

## Monitoring And Alerting

```bash
kubectl -n monitoring get pods,pvc
flux -n monitoring get helmrelease kube-prometheus-stack
kubectl -n monitoring get prometheus,alertmanager
```

Expected:

- monitoring Pods are running;
- Prometheus, Alertmanager, and Grafana PVCs are bound;
- the HelmRelease is `Ready=True`.

Alert state is visible in Prometheus and Alertmanager. External notifications
are not enabled yet; Alertmanager uses a `null` receiver until the notification
destination is chosen.

## Vault Health

Vault uses manual unseal. After node or Pod restarts, check every Vault Pod:

```bash
kubectl -n vault get pods -o wide
kubectl -n vault exec vault-0 -- vault status
kubectl -n vault exec vault-1 -- vault status
kubectl -n vault exec vault-2 -- vault status
```

Use `runbooks/vault-manual-unseal.md` when any Pod reports `Sealed true`.

## Virtualization Health

```bash
kubectl -n kubevirt get kubevirt kubevirt
kubectl -n kubevirt get pods
kubectl -n cdi get cdi cdi
kubectl -n cdi get pods
kubectl get ciliumloadbalancerippool vm-lan
kubectl get ciliuml2announcementpolicy vm-lan
kubectl -n vm-workloads get computeinstances.platform.kanadome.com -o wide
kubectl -n vm-workloads get vm,vmi,pvc,svc -o wide
kubectl get runtimeclass kata
kubectl get nodes -o custom-columns='NAME:.metadata.name,KATA:.metadata.labels.extensions\.talos\.dev/kata-containers,KVM:.status.allocatable.devices\.kubevirt\.io/kvm,TUN:.status.allocatable.devices\.kubevirt\.io/tun,VHOSTNET:.status.allocatable.devices\.kubevirt\.io/vhost-net'
```

Expected:

- KubeVirt is `Deployed`;
- KubeVirt conditions show `Available=True` and `Degraded=False`;
- `CiliumLoadBalancerIPPool/vm-lan` covers `192.168.11.240-249`;
- `ComputeInstance/vm-workloads/debian-12-lan` has a non-empty phase and is not
  waiting for the SSH key Secret;
- the generated `VirtualMachine/vm-workloads/debian-12-lan` is Running and
  Ready;
- `Service/vm-workloads/debian-12-lan-ssh` has an external IP from
  `192.168.11.240-249`;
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

## Platform API Health

```bash
flux -n crossplane-system get helmrelease crossplane
kubectl -n crossplane-system get pods
flux -n cnpg-system get helmrelease cloudnative-pg
kubectl -n cnpg-system get pods
kubectl -n postgres-smoke get clusters.postgresql.cnpg.io smoke-pg
kubectl -n postgres-smoke get pods,pvc,secret
flux -n crossview get helmrelease crossview
kubectl -n crossview get pods,svc,pvc
flux -n vcluster-platform get helmrelease vcluster-platform
kubectl -n vcluster-platform get pods,svc,pvc,externalsecret
flux -n vcluster-dev get helmrelease dev-vcluster
kubectl -n vcluster-dev get pods,svc,pvc
flux -n cert-manager get helmrelease cert-manager
kubectl -n cert-manager get deploy,pods
kubectl -n kratix-platform-system get deploy,pods,certificate,issuer
kubectl get provider.pkg.crossplane.io provider-kubernetes
kubectl get function.pkg.crossplane.io function-go-templating function-auto-ready
kubectl get clusterproviderconfig.kubernetes.m.crossplane.io in-cluster
kubectl get xrd computeinstances.platform.kanadome.com
kubectl get composition.apiextensions.crossplane.io standard-computeinstance
kubectl get xrd vmclaims.platform.kanadome.com
kubectl get composition.apiextensions.crossplane.io standard-vmclaim
kubectl api-resources | grep crossplane
kubectl api-resources --api-group=kubernetes.m.crossplane.io
kubectl api-resources --api-group=platform.kanadome.com
kubectl api-resources --api-group=postgresql.cnpg.io
kubectl api-resources --api-group=platform.kratix.io
```

Expected:

- the Crossplane HelmRelease is `Ready=True`;
- Crossplane and RBAC Manager Pods are running;
- the CloudNativePG HelmRelease is `Ready=True`;
- the CloudNativePG operator Pod is running;
- `postgres-smoke/smoke-pg` is healthy;
- the smoke cluster PVC is bound;
- the Crossview HelmRelease is `Ready=True`;
- Crossview app and PostgreSQL Pods are running;
- Crossview PVC is bound;
- the vCluster Platform HelmRelease is `Ready=True`;
- `Deployment/loft` is ready and `PVC/loft-audit` is bound;
- the development vCluster HelmRelease is `Ready=True`;
- `StatefulSet/dev-vcluster` is ready and its PVC is bound;
- the cert-manager HelmRelease is `Ready=True`;
- cert-manager controller, webhook, and cainjector Pods are ready;
- `Deployment/kratix-platform-controller-manager` is ready;
- `Provider/provider-kubernetes` is healthy;
- `Function/function-go-templating` and `Function/function-auto-ready` are
  healthy;
- `ClusterProviderConfig/in-cluster` exists;
- `XRD/computeinstances.platform.kanadome.com` is established;
- `Composition/standard-computeinstance` exists;
- `XRD/vmclaims.platform.kanadome.com` is established;
- `Composition/standard-vmclaim` exists;
- Crossplane CRDs are registered.
- provider-kubernetes namespaced API resources are registered.
- `platform.kanadome.com/v1alpha1` exposes `ComputeInstance`.
- `platform.kanadome.com/v1alpha1` still exposes the legacy `VMClaim`.
- CloudNativePG CRDs are registered.
- Kratix platform API resources are registered.

## Public Endpoint Health

```bash
for url in \
  https://kite.kanadome.com \
  https://hubble.kanadome.com \
  https://ceph.kanadome.com \
  https://flux.kanadome.com \
  https://kubevirt-manager.kanadome.com
do
  curl -k -sS -o /dev/null -w "$url %{http_code}\n" "$url"
done
```

Expected: `200` for every URL.

## Cilium Kubernetes API Endpoint

Cilium is configured with `k8sServiceHost: localhost` and
`k8sServicePort: 7445`, which uses Talos KubePrism on each node. If KubePrism
is disabled or moved, update
`gitops/infrastructure/network/cilium/helmrelease.yaml` before reconciling
Cilium.
