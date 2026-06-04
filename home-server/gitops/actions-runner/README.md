# GitHub Actions Runner Controller

This directory deploys GitHub Actions Runner Controller (ARC) and one runner
scale set for Kairos image builds.

Runner scale set:

```text
kairos-k8s
```

The `Build Kairos image` workflow should use:

```text
run_location: k8s-self-hosted
runner_label: kairos-k8s
garage_endpoint_url: auto
```

With those inputs the workflow runs inside Kubernetes and uploads directly to
Garage through:

```text
http://garage.garage.svc.cozy.local:3900
```

The runner uses ARC `dind` container mode because AuroraBoot requires Docker and
privileged image-build behavior. Keep `maxRunners: 1` unless there is a
dedicated builder node pool.

Authentication comes from the SOPS-managed Secret:

```text
home-server/secrets/actions-runner/github-runner-auth.enc.yaml
```

Long term, prefer replacing the personal access token with a GitHub App scoped
only to this repository.
