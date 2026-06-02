# Knative

Knative Serving and Eventing are installed by Flux from pinned upstream release
manifests.

## Components

- Knative Serving: `knative-v1.22.1`
- Knative Eventing: `knative-v1.22.1`
- Knative Kourier ingress: `knative-v1.22.1`
- Kourier LoadBalancer IP: `192.168.11.241`
- Knative domain: `192.168.11.241.sslip.io`

## Status

```bash
kubectl get pods -n knative-serving
kubectl get pods -n knative-eventing
kubectl get pods -n kourier-system
kubectl get svc -n kourier-system kourier
kubectl get crd | grep knative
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
curl http://hello.knative-demo.192.168.11.241.sslip.io
```

## Notes

- Kourier is used instead of Istio to keep the home cluster lightweight.
- Scale-to-zero is provided by Knative Serving's default autoscaler.
- Knative Eventing installs the core eventing components and default in-memory
  channel/broker components from the upstream `eventing.yaml` bundle.
