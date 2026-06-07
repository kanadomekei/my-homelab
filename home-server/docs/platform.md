# Platform API

Crossplane provides the platform API layer for future self-service resources.
It is installed as a Flux-managed Helm release in `crossplane-system`.

## Current State

| Item | Value |
| --- | --- |
| Namespace | `crossplane-system` |
| Helm chart | `crossplane-stable/crossplane` |
| Chart version | `2.3.1` |
| App version | `2.3.1` |
| GitOps path | `gitops/platform/crossplane` |
| Metrics | enabled |

No Providers, Functions, Configurations, XRDs, Compositions, or Claims are
installed yet. This first step installs the Crossplane control plane only.

## Crossview

Crossview provides a dashboard for Crossplane resources.

| Item | Value |
| --- | --- |
| Namespace | `crossview` |
| Helm chart | `crossview/crossview` |
| Chart version | `4.4.0` |
| App version | `v4.4.0` |
| GitOps path | `gitops/platform/crossview` |
| URL | `https://crossview.kanadome.com` |
| Origin service | `http://crossview-service.crossview.svc.cluster.local:80` |

Crossview credentials are stored in Vault at
`secret/data/crossview/config` and materialized by External Secrets Operator as
`crossview/crossview-secrets`.

Required Vault keys:

- `admin-username`
- `admin-password`
- `db-password`
- `session-secret`

Crossview should remain protected by Cloudflare Access because it exposes
cluster and Crossplane operational state.

## CloudNativePG

CloudNativePG provides the PostgreSQL operator layer for future database
self-service APIs.

| Item | Value |
| --- | --- |
| Namespace | `cnpg-system` |
| Helm chart | `cnpg/cloudnative-pg` |
| Chart version | `0.28.2` |
| App version | `1.29.1` |
| GitOps path | `gitops/platform/cloudnative-pg` |
| Scope | cluster-wide |
| PodMonitor | enabled |
| Grafana dashboard | installed in `monitoring` |

No application PostgreSQL clusters are created by this operator install. Create
database clusters only after the backup, secret, and ownership model for the
target application is defined.

## PostgreSQL Smoke Cluster

A small CloudNativePG cluster validates the operator and Ceph-backed PostgreSQL
storage path.

| Item | Value |
| --- | --- |
| Namespace | `postgres-smoke` |
| Cluster | `smoke-pg` |
| Instances | `1` |
| PostgreSQL image | `ghcr.io/cloudnative-pg/postgresql:17` |
| Storage | `1Gi` on `ceph-block` |
| Database | `app` |
| Owner | `app` |

This is a smoke-test database, not a production application database. It has no
scheduled backup policy yet.

## vCluster Platform

vCluster Platform provides the UI and management plane for creating and
operating virtual Kubernetes clusters.

| Item | Value |
| --- | --- |
| Namespace | `vcluster-platform` |
| Helm chart | `loft/vcluster-platform` |
| Chart version | `4.9.1` |
| GitOps path | `gitops/platform/vcluster-platform` |
| URL | `https://vcluster.kanadome.com` |
| Origin service | `http://loft.vcluster-platform.svc.cluster.local:80` |
| Storage | `10Gi` on `ceph-block` |
| Cost control | disabled |

The admin password is stored in Vault at
`secret/data/vcluster-platform/admin`, materialized by External Secrets
Operator as `vcluster-platform/vcluster-platform-admin`, and injected into the
Helm release with `valuesFrom`.

vCluster Platform should remain protected by Cloudflare Access because it can
create and manage tenant-like Kubernetes environments.

The built-in cost control dashboard is disabled. It otherwise provisions
Platform-managed Prometheus instances with large persistent volumes, while this
cluster already runs kube-prometheus-stack.

## Development vCluster

A small OSS vCluster instance validates the virtual cluster path before adding
self-service templates.

| Item | Value |
| --- | --- |
| Namespace | `vcluster-dev` |
| Helm chart | `loft/vcluster` |
| Chart version | `0.34.1` |
| Release | `dev-vcluster` |
| GitOps path | `gitops/platform/dev-vcluster` |
| Storage | `5Gi` on `ceph-block` |

This virtual cluster is for platform validation and development workflows. Do
not treat it as a production tenant until backup, quota, network policy, and
identity boundaries are defined.

## Kratix

Kratix provides a framework for building self-service platform APIs as
Promises. It is installed as a GitOps-managed upstream release manifest.

| Item | Value |
| --- | --- |
| Namespace | `kratix-platform-system` |
| Release | `latest` |
| Manifest digest | `sha256:4365eae6d6b93367cfbef7324b5f4b6663a1b22c69265bf3fa216307e2d2ef7a` |
| GitOps path | `gitops/platform/kratix` |
| Controller | `kratix-platform-controller-manager` |
| Certificate dependency | `cert-manager` |

No Promises, Destinations, or StateStores are installed yet. The first useful
Promise should model a narrow service, such as a PostgreSQL request backed by
CloudNativePG or an app environment backed by Knative.

## Intended Use

Crossplane should be used to define higher-level platform resources, such as:

- application PostgreSQL instances;
- VM request abstractions backed by KubeVirt;
- application environments that combine namespace, database, secrets,
  monitoring, backup labels, and public access configuration.

Flux remains the source-of-truth reconciler. The expected flow is:

```text
Git
  -> Flux applies Crossplane Claims or Composite Resources
    -> Crossplane expands them into concrete Kubernetes resources
```

## Design Rules

- Start with one narrow Composition before building a broad platform API.
- Prefer GitOps-managed Claims over ad-hoc `kubectl apply`.
- Keep Provider credentials in Vault and materialize them with External Secrets.
- Do not let Crossplane manage Flux bootstrap, Vault bootstrap, or other
  resources that Crossplane itself depends on.
- Keep generated user-facing APIs small: use sizes such as `small`, `medium`,
  and `large` rather than exposing every backend field.

## Next Candidate

The first useful Composition should likely be PostgreSQL backed by
CloudNativePG, once its backup model is settled for application databases.

The first useful Kratix Promise should likely expose the same PostgreSQL
capability through a developer-facing API or Backstage template, so Crossplane
and Kratix can be compared against the same concrete service.
