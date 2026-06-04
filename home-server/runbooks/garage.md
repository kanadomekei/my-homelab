# Garage Object Storage

Garage is the planned in-cluster S3-compatible object store for home platform
artifacts. The first intended use is storing Kairos raw/qcow2 images that can be
imported by KubeVirt DataVolumes.

## Current Design

```text
Kairos image builder
  -> Garage S3 bucket: kairos-images
  -> KubeVirt DataVolume HTTP/S3 import or temporary HTTP bridge
  -> KubeVirt VM disk
```

Garage is deployed by Flux from:

```text
/home/kanadome/my-cozystack/home-server/gitops/garage
```

The internal service endpoints are:

```text
S3 API:     http://garage.garage.svc.cozy.local:3900
S3 website: http://garage.garage.svc.cozy.local:3902
```

For CDI imports from tenant namespaces, Garage is also exposed through Traefik
and the existing Cloudflare wildcard tunnel:

```text
https://garage.kanadome.com
  -> Cloudflare Tunnel
  -> Traefik web entrypoint
  -> garage/garage:3900
```

This route exposes the S3 API hostname, but the bucket still requires S3
credentials. Do not enable anonymous bucket access for VM images.

Design note:

```text
Cloudflare Tunnel is not the desired long-term transport for internal image
imports.
```

The `garage.kanadome.com` path is a temporary compatibility path for CDI because
`tenant-root` cannot directly reach the Garage Service today. The preferred
future design is an internal-only import path from tenant namespaces to Garage.
Do not remove the current route until that internal path is implemented and
validated.

## Current Cluster State

Garage has been deployed in the `garage` namespace:

```text
GitRepository: garage
HelmRelease:  garage
Pods:         garage-0, garage-1, garage-2
Bucket:       kairos-images
S3 Secret:    garage/kairos-images-s3-credentials
CDI Secret:   tenant-root/garage-kairos-cdi-s3-credentials
```

The S3 Secret is stored as a SOPS-encrypted manifest:

```text
/home/kanadome/my-cozystack/home-server/secrets/garage/kairos-images-s3-credentials.enc.yaml
/home/kanadome/my-cozystack/home-server/secrets/garage/garage-kairos-cdi-s3-credentials.enc.yaml
```

GitHub Actions also needs Garage credentials to upload images. Store these as
repository secrets:

```text
GARAGE_KAIROS_ACCESS_KEY_ID
GARAGE_KAIROS_SECRET_ACCESS_KEY
```

Use a Garage key scoped to the `kairos-images` bucket. Prefer a dedicated CI
write key rather than reusing human/operator credentials.

## Kairos Image Object Policy

The `kairos-images` bucket stores immutable qcow2 image artifacts.

Use this object layout:

```text
kairos/<image_name>/<image_version>/<image_name>-<image_version>.qcow2
kairos/<image_name>/<image_version>/SHA256SUMS
```

Examples:

```text
kairos/ubuntu/24.04-v3.7.2-home.1/ubuntu-24.04-v3.7.2-home.1.qcow2
kairos/ubuntu/24.04-v3.7.2-home.1/SHA256SUMS
```

Do not overwrite objects in place. Build a new `image_version` instead.

Git stores the authoritative image catalog:

```text
home-server/images/kairos/catalog/
```

Each catalog entry records the Garage object key, URL, SHA256, size, channel,
and retention date. Use the catalog to decide which image a VM should boot.

Retention policy:

```text
stable        keep indefinitely unless deliberately superseded
candidate     keep for 180 days by default
experimental  keep for 30 days by default
```

Run the `Prune Kairos images` GitHub Actions workflow in dry-run mode before
deleting expired objects. The workflow deletes only objects whose catalog entry
has a `retention.deleteAfter` date on or before the selected date.

## Storage Sizing

The initial PoC values are:

```text
replicas: 3
replication factor: 3
meta PVC: 1Gi x 3
data PVC: 10Gi x 3
StorageClass: replicated
```

This is enough to validate the workflow and store small Kairos image artifacts.
Increase `persistence.data.size` before relying on it for many images or large
release history.

## First Deployment Check

After Flux applies the manifests:

```bash
kubectl -n garage get pods,pvc
kubectl -n garage exec -it garage-0 -- ./garage status
```

Expected pods:

```text
garage-0
garage-1
garage-2
```

## Initial Layout

Garage requires a cluster layout before it can store data. Get node IDs:

```bash
kubectl -n garage exec -it garage-0 -- ./garage status
```

Assign each node. Use the node IDs shown by `garage status`; short prefixes are
accepted when unambiguous.

```bash
kubectl -n garage exec -it garage-0 -- ./garage layout assign <garage-0-node-id> -z home -c 10G -t garage-0
kubectl -n garage exec -it garage-0 -- ./garage layout assign <garage-1-node-id> -z home -c 10G -t garage-1
kubectl -n garage exec -it garage-0 -- ./garage layout assign <garage-2-node-id> -z home -c 10G -t garage-2
kubectl -n garage exec -it garage-0 -- ./garage layout show
kubectl -n garage exec -it garage-0 -- ./garage layout apply --version 1
```

If `layout show` displays a different next version, use that version number in
the apply command.

## Create Kairos Bucket

Create a key and bucket for Kairos image artifacts:

```bash
kubectl -n garage exec -it garage-0 -- ./garage key create kairos-images-key
kubectl -n garage exec -it garage-0 -- ./garage bucket create kairos-images
kubectl -n garage exec -it garage-0 -- ./garage bucket allow kairos-images --read --write --key kairos-images-key
kubectl -n garage exec -it garage-0 -- ./garage key info kairos-images-key
```

Store the generated access key and secret key in SOPS before using them from CI
or an image build job. Do not commit plaintext credentials.

## Upload From Inside the Cluster

For an internal Kubernetes Job or debug pod:

```text
AWS_ENDPOINT_URL=http://garage.garage.svc.cozy.local:3900
AWS_REGION=garage
AWS_ACCESS_KEY_ID=<from SOPS secret>
AWS_SECRET_ACCESS_KEY=<from SOPS secret>
BUCKET=kairos-images
```

Use path-style S3 access if the client supports it. Garage supports path-style
URLs such as:

```text
http://garage.garage.svc.cozy.local:3900/kairos-images/<object>
```

## KubeVirt Import Path

KubeVirt CDI S3 import works with Garage when the DataVolume uses the public
Traefik endpoint:

```text
DataVolume in tenant-root
  -> https://garage.kanadome.com/kairos-images/<object>
  -> Cloudflare Tunnel
  -> Traefik
  -> Garage S3
```

Important details:

- `tenant-root` cannot directly reach `garage.garage.svc.cozy.local:3900`
  because of tenant network separation.
- The DataVolume needs
  `cdi.kubevirt.io/storage.bind.immediate.requested: "true"` with the
  `replicated` StorageClass; otherwise it can stay in `PendingPopulation`
  waiting for a first consumer.
- CDI derives the S3 signing region from the endpoint's first DNS label.
  Use `garage.kanadome.com`, not `garage-images.kanadome.com`, because the
  Garage region is `garage`.
- The CDI Secret must be in the same namespace as the DataVolume and must use
  the keys `accessKeyId` and `secretKey`.

Long-term target:

```text
DataVolume in tenant-root
  -> internal-only Garage endpoint
  -> Garage S3
```

The intent is to avoid using Cloudflare Tunnel for private artifact movement.
This keeps VM image import independent from public ingress and Cloudflare
Tunnel availability.

## Internal-Only Import Validation

Validated on 2026-06-04:

```text
tenant-root pod -> garage.garage.svc.cozy.local:3900
```

Result before policy:

```text
timeout
```

Result after allowing `tenant-root` egress to Garage pods on TCP 3900:

```text
HTTP 403 from Garage without credentials
CDI DataVolume import: Succeeded 100%
```

The successful CDI test used:

```text
http://garage.garage.svc.cozy.local:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-home.1/ubuntu-24.04-v3.7.2-home.1.qcow2
```

Required permanent policy shape:

```text
namespace: tenant-root
allow egress to:
  namespace: garage
  pods: app.kubernetes.io/name=garage
  port: 3900/TCP
```

Do not add a restrictive Garage namespace ingress policy unless it also allows
Garage pod-to-pod communication. A test policy that allowed only
`tenant-root -> garage:3900` broke Garage quorum because Garage nodes also need
to communicate with each other.

Example:

```yaml
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  name: example-kairos-root
  namespace: tenant-root
  annotations:
    cdi.kubevirt.io/storage.bind.immediate.requested: "true"
spec:
  contentType: kubevirt
  source:
    s3:
      url: https://garage.kanadome.com/kairos-images/kairos/hadron/v4.1.0/kairos-poc-ssh.qcow2
      secretRef: garage-kairos-cdi-s3-credentials
  storage:
    storageClassName: replicated
    resources:
      requests:
        storage: 10Gi
```

Validated object:

```text
s3://kairos-images/kairos/hadron/v4.1.0/kairos-poc-ssh.qcow2
size:   378339328 bytes
sha256: b6d84befc4bf32561f3f52d48be8f39cab0c5bdc7d8a8a30b4d2c41ed8eb6a07
```

## Operational Notes

- Garage is not a drop-in replacement for every AWS S3 feature.
- Bucket versioning and AWS-style bucket policies are not supported in the same
  way as AWS S3.
- Keep Garage internal until there is a clear reason to expose it.
- Back up Garage metadata and data PVCs before treating it as durable source of
  truth.
- For production use, revisit zone placement. The current `home` zone is enough
  for a single home cluster PoC, not for site-level failure tolerance.
