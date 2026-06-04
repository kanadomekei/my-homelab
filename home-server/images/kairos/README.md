# Kairos Images

This directory records Kairos image artifacts built for KubeVirt VMs.

The image build workflow uploads qcow2 images to Garage and opens a pull request
with a catalog entry under `catalog/`.

The catalog is intentionally not applied to Kubernetes. It is Git metadata for
reviewing which immutable image artifacts exist and which Garage object URL a VM
manifest should reference.

## Current Standard

The standard image family is:

```text
image_name: ubuntu
channel: stable
```

The current stable version is recorded in:

```text
catalog/ubuntu-24-04-v3-7-2-home-1.yaml
```

VM creation should normally specify only `image_name` and `image_version`. The
create workflow resolves the matching catalog entry and records the Garage URL
and SHA256 in the generated pull request.

## Build And Retention

Use the `Build Kairos image` GitHub Actions workflow to build and upload a new
qcow2 image.

The workflow:

```text
AuroraBoot builds raw disk
  -> qemu-img converts to qcow2
  -> SHA256SUMS is generated
  -> qcow2 and SHA256SUMS are uploaded to Garage
  -> catalog pull request is opened
```

Use immutable object paths:

```text
kairos/<image_name>/<image_version>/<image_name>-<image_version>.qcow2
kairos/<image_name>/<image_version>/SHA256SUMS
```

Set `image_channel` and `retention_days` when building:

```text
stable        keep normal VM images; use retention_days=0 for no expiry
candidate     keep images under validation; suggested retention_days=180
experimental  keep PoC images briefly; suggested retention_days=30
```

Use the `Prune Kairos images` workflow to find expired catalog entries. Manual
runs default to dry-run mode. The scheduled run deletes expired Garage objects
and opens a PR that removes the matching catalog entries from Git.

Use the `Promote Kairos image` workflow after validating a candidate image. It
opens a pull request that updates only catalog lifecycle metadata:

```text
channel
retention.days
retention.deleteAfter
```

The current in-cluster build PoC is documented in `k8s-build/`. It is not
GitOps-applied and should be run only as an explicit operator experiment.
