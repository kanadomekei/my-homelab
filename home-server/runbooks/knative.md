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

There is no always-on `slow-hello` service in GitOps. Create a temporary
Knative service when autoscaling needs to be tested, then delete it after the
test.

Watch the autoscaler:

```bash
kubectl get podautoscaler,revision,pods -n tenant-root -w
```

For a visible small-cluster test, use a service that waits about one second per
request with:

```text
containerConcurrency: 2
autoscaling target: 2
max scale: 10
```

## Autoscaling Defaults

Use these starting points for new Knative services. Tune after measuring actual
latency, CPU, and memory.

| Workload type | `containerConcurrency` | `autoscaling.knative.dev/target` | `min-scale` | `max-scale` |
| --- | ---: | ---: | ---: | ---: |
| Small UI/API | `10` | `10` | `0` | `5` |
| Slow API or external API wrapper | `2` | `2` | `0` | `10` |
| Latency-sensitive internal API | `5` | `5` | `1` | `10` |
| Batch-like HTTP worker | `1` | `1` | `0` | `10` |

Guidance:

- Use `min-scale: "0"` when cold starts are acceptable.
- Use `min-scale: "1"` when the app is used interactively and cold starts are
  painful.
- Keep `max-scale` conservative on the home cluster so one service cannot take
  all node capacity.
- Match `target` to the concurrency the app can handle while staying within the
  desired latency.
- For one-off scale tests, `containerConcurrency: 2` and `target: "2"` make
  autoscaling easy to observe.

## Notes

- Kourier is used instead of Istio to keep the home cluster lightweight.
- Scale-to-zero is provided by Knative Serving's default autoscaler.
- Knative Eventing installs the core eventing components and default in-memory
  channel/broker components from the upstream `eventing.yaml` bundle.
