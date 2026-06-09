# Harbor

Harbor is the internal container registry for platform-owned images.

The registry is exposed on the LAN only:

- namespace: `harbor`;
- Helm chart: `harbor/harbor` from `https://helm.goharbor.io`;
- exposure: Cilium L2 `LoadBalancer`;
- LAN DNS name: `harbor.lan.kanadome.com`;
- LAN IP: `192.168.11.230`;
- TLS: cert-manager `Certificate/harbor-tls` issued by
  `ClusterIssuer/letsencrypt-cloudflare-dns01`;
- storage: Ceph RBD through `ceph-block`;
- registry data: `20Gi`;
- image scanner: Trivy disabled for the first install.

Harbor secrets are read from Vault path `secret/data/harbor/config` through
External Secrets Operator and materialized as `harbor/harbor-secrets`.

Do not expose this release through Cloudflare Tunnel or a public LoadBalancer
without a separate access policy review. The DNS record may exist in Cloudflare
for certificate automation, but it points at a private LAN address.
