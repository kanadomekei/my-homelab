# Harbor

Harbor is the internal container registry for platform-owned images.

The initial install is intentionally cluster-internal:

- namespace: `harbor`;
- Helm chart: `harbor/harbor` from `https://helm.goharbor.io`;
- exposure: `ClusterIP`;
- storage: Ceph RBD through `ceph-block`;
- registry data: `20Gi`;
- image scanner: Trivy disabled for the first install.

Secrets are read from Vault path `secret/data/harbor/config` through External
Secrets Operator and materialized as `harbor/harbor-secrets`.

Public or LAN access should be designed separately. Do not switch this release
to `LoadBalancer` or Cloudflare Tunnel until TLS, container runtime trust, and
admin access policy are defined.
