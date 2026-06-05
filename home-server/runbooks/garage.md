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

Garage is still exposed through Traefik and the existing Cloudflare wildcard
tunnel for human/off-cluster inspection:

```text
https://garage.kanadome.com
  -> Cloudflare Tunnel
  -> Traefik web entrypoint
  -> garage/garage:3900
```

This route exposes the S3 API hostname, but the bucket still requires S3
credentials. Do not enable anonymous bucket access for VM images. Do not use
this route as the default path for internal CDI imports.

Design note:

```text
Cloudflare Tunnel is not the desired long-term transport for internal image
imports.
```

The `garage.kanadome.com` path is kept for compatibility and inspection. The
default CDI import path should use the internal Garage Service URL from the VM
namespace.

## Current Cluster State

Garage has been deployed in the `garage` namespace:

```text
GitRepository: garage
HelmRelease:  garage
Pods:         garage-0, garage-1, garage-2
Bucket:       kairos-images
S3 Secret:    garage/kairos-images-s3-credentials
CDI Secret:   vm/garage-kairos-cdi-s3-credentials
Legacy CDI Secret: tenant-root/garage-kairos-cdi-s3-credentials
```

The S3 Secret is stored as a SOPS-encrypted manifest:

```text
/home/kanadome/my-cozystack/home-server/secrets/garage/kairos-images-s3-credentials.enc.yaml
/home/kanadome/my-cozystack/home-server/secrets/garage/garage-kairos-cdi-s3-credentials.enc.yaml
/home/kanadome/my-cozystack/home-server/secrets/garage/garage-kairos-cdi-s3-credentials-vm.enc.yaml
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
kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/SHA256SUMS
```

Do not overwrite objects in place. Build a new `image_version` instead. Do not
use `latest.qcow2` from VM manifests. Mutable aliases make VM rebuilds
non-reproducible because the same Git revision can point at different bytes over
time.

`SHA256SUMS` is uploaded next to every qcow2 object. It is used for review and
auditability:

```text
<sha256>  <image_name>-<image_version>.qcow2
```

The catalog stores the same SHA256 value. When reviewing an image catalog PR,
the expected relationship is:

```text
SHA256SUMS value == catalog spec.sha256
catalog spec.objectKey points at the qcow2 object
catalog spec.internalImportURL points at the same object through the internal Service URL
```

Git stores the authoritative image catalog:

```text
home-server/images/kairos/catalog/
```

Each catalog entry records the Garage object key, public URL, internal import
URL, SHA256, size, channel, and retention date. Use the catalog to decide which
image a VM should boot.

Retention policy:

```text
stable        keep indefinitely unless deliberately superseded
candidate     keep for 180 days by default
experimental  keep for 30 days by default
```

The `Prune Kairos images` GitHub Actions workflow has two paths:

- manual `dry_run=true`: list expired catalog entries and Garage objects;
- scheduled or manual `dry_run=false`: delete expired Garage objects and open a
  PR removing the matching catalog files.

The workflow deletes only objects whose catalog entry has a
`retention.deleteAfter` date on or before the selected date. Entries with
`deleteAfter: never` are never pruned automatically.

Use the `Promote Kairos image` workflow to move a validated image between
channels. Promotion updates only the Git catalog metadata and opens a pull
request; it does not copy, rename, or overwrite Garage objects.

Promotion examples:

```text
candidate -> stable        retention_days=0
experimental -> candidate  retention_days=180
stable -> candidate        retention_days=180, if demoting a no-longer-standard image
```

Old image deletion procedure:

1. Confirm no VM manifest references the catalog entry or object key.
2. Run `Prune Kairos images` with `dry_run=true`.
3. Review the listed qcow2 object and matching `SHA256SUMS`.
4. Run `Prune Kairos images` with `dry_run=false`, or wait for the scheduled run.
5. Review and merge the catalog cleanup PR opened by the workflow.

Keep at least one known-good Ubuntu Kairos stable image available before
deleting candidates or experimental images.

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

An operator-only Kubernetes build PoC is stored in:

```text
home-server/images/kairos/k8s-build/
```

It is intentionally not included in GitOps. The PoC runs a privileged Job in the
dedicated `kairos-build` namespace, builds a qcow2 image, and uploads it to the
internal Garage Service URL. This is the direction to validate before removing
the external `garage.kanadome.com` upload path.

Validated on 2026-06-04:

```text
Kubernetes Job: kairos-build/kairos-image-build-poc
Image:          ubuntu 24.04-v3.7.2-k8s-poc.2
Upload URL:     http://garage.garage.svc.cozy.local:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-poc.2/ubuntu-24.04-v3.7.2-k8s-poc.2.qcow2
SHA256:         95bc793d58a2d40c4162a8e8c3d9676fef6c5b9ec2adfa9e954fe3f06f1d944b
Size:           1520893952 bytes
```

The live PoC namespace was deleted after validation so the temporary GitHub
token Secret and copied Garage credentials did not remain in the cluster.

## KubeVirt Import Path

KubeVirt CDI S3 import should use the internal Garage Service URL:

```text
DataVolume in vm
  -> http://garage.garage.svc.cozy.local:3900/kairos-images/<object>
  -> Garage S3
```

Important details:

- The target VM namespace needs the GitOps-managed Cilium egress policy. New
  Kairos VMs use `home-server/gitops/garage/vm-egress-policy.yaml`; existing
  legacy validation VMs in `tenant-root` use
  `home-server/gitops/garage/tenant-root-egress-policy.yaml`.
- The DataVolume needs
  `cdi.kubevirt.io/storage.bind.immediate.requested: "true"` with the
  `replicated` StorageClass; otherwise it can stay in `PendingPopulation`
  waiting for a first consumer.
- The CDI Secret must be in the same namespace as the DataVolume and must use
  the keys `accessKeyId` and `secretKey`.

Compatibility path:

```text
DataVolume in vm
  -> https://garage.kanadome.com/kairos-images/<object>
  -> Cloudflare Tunnel
  -> Traefik
  -> Garage S3
```

This should remain available while useful, but it is no longer the preferred
path for private artifact movement.

## Internal-Only Import Validation

Validated on 2026-06-04:

```text
target namespace pod -> garage.garage.svc.cozy.local:3900
```

Result before policy:

```text
timeout
```

Result after allowing target namespace egress to Garage pods on TCP 3900:

```text
HTTP 403 from Garage without credentials
CDI DataVolume import: Succeeded 100%
```

The successful CDI test used:

```text
http://garage.garage.svc.cozy.local:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
```

GitOps policy:

```text
home-server/gitops/garage/vm-egress-policy.yaml
home-server/gitops/garage/tenant-root-egress-policy.yaml  # legacy validation VMs
```

Do not add a restrictive Garage namespace ingress policy unless it also allows
Garage pod-to-pod communication. A test policy that allowed only one client
namespace to reach Garage broke Garage quorum because Garage nodes also need to
communicate with each other.

Example:

```yaml
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  name: example-kairos-root
  namespace: vm
  annotations:
    cdi.kubevirt.io/storage.bind.immediate.requested: "true"
spec:
  contentType: kubevirt
  source:
    s3:
      url: http://garage.garage.svc.cozy.local:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
      secretRef: garage-kairos-cdi-s3-credentials
  storage:
    storageClassName: replicated
    resources:
      requests:
        storage: 20Gi
```

Validated object:

```text
s3://kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
size:   1542586368 bytes
sha256: d5ef1d0bec4718c6e9c77c37699c65d57f1f40894b1a8aa22d14f3ea3a7ff8af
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
