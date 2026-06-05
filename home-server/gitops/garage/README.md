# Garage

Garage is the planned in-cluster S3-compatible object store for home platform
artifacts such as Kairos raw/qcow2 images.

This deployment is intentionally internal-only:

- S3 API: `http://garage.garage:3900`
- S3 website API: `http://garage.garage:3902`
- Public and private Ingress are disabled by default.

Target namespaces that import Kairos images need egress to CoreDNS on
`53/TCP,UDP` and to Garage on `3900/TCP`.

The first target bucket is `kairos-images`. See
`/home/kanadome/my-cozystack/home-server/runbooks/garage.md` for cluster layout
and bucket initialization.
