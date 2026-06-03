# Knative

Knative Serving and Eventing are installed by Flux from pinned upstream release
manifests.

## Components

- Knative Serving: `knative-v1.22.1`
- Knative Eventing: `knative-v1.22.1`
- Knative Kourier ingress: `knative-v1.22.1`
- Kourier public entry: Traefik -> `kourier-system/kourier-internal`
- Knative domain: `kanadome.com`
- Knative URL template: `{{service}}-{{namespace}}.kanadome.com`

## Status

```bash
kubectl get pods -n knative-serving
kubectl get pods -n knative-eventing
kubectl get pods -n kourier-system
kubectl get svc -n kourier-system kourier kourier-internal
kubectl get ingressroute -n kourier-system knative-public
kubectl get crd | grep knative
```

## Public Route

Knative services are reachable through Cloudflare Tunnel and Traefik.

```text
<service>-<namespace>.kanadome.com
  -> Cloudflare Tunnel wildcard route
  -> Traefik web entrypoint
  -> kourier-system/kourier-internal
  -> Knative Service
```

Kourier no longer exposes a dedicated MetalLB LoadBalancer. Public traffic enters
through Traefik and then uses the internal Kourier Service:

```text
Cloudflare Tunnel
  -> Traefik
  -> kourier-system/kourier-internal
  -> Knative Service
```

## Smoke Test

```bash
kubectl create namespace knative-demo
kubectl apply -n knative-demo -f - <<'EOF'
apiVersion: serving.knative.dev/v1
kind: Service
metadata:
  name: hello
spec:
  template:
    spec:
      containers:
        - image: gcr.io/knative-samples/helloworld-go
          env:
            - name: TARGET
              value: home-cloud
EOF

kubectl get ksvc -n knative-demo
curl https://hello-knative-demo.kanadome.com
```

## Scale Test

`slow-hello` is a GitOps-managed Knative service for autoscaling tests. Each
request waits one second before returning a response.

```text
https://slow-hello-tenant-root.kanadome.com
```

Watch the autoscaler:

```bash
kubectl get podautoscaler,revision,pods -n tenant-root -w
```

Generate load:

```bash
ab -n 200 -c 20 https://slow-hello-tenant-root.kanadome.com/
```

The service uses:

```text
containerConcurrency: 2
autoscaling target: 2
max scale: 10
```

This keeps the target low enough that scaling is visible on a small home
cluster.

## Notes

- Kourier is used instead of Istio to keep the home cluster lightweight.
- Scale-to-zero is provided by Knative Serving's default autoscaler.
- Knative Eventing installs the core eventing components and default in-memory
  channel/broker components from the upstream `eventing.yaml` bundle.
