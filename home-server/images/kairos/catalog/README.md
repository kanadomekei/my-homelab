# Kairos Image Catalog

This directory is the GitOps catalog for Kairos VM disk artifacts stored in
Garage.

Catalog files are not Kubernetes resources. They are reviewable metadata used
by the image build workflow and the Kairos VM creation workflow.

## Naming

Use immutable versioned object paths:

```text
s3://kairos-images/kairos/<image_name>/<image_version>/<image_name>-<image_version>.qcow2
s3://kairos-images/kairos/<image_name>/<image_version>/SHA256SUMS
```

Do not use `latest.qcow2` for VM manifests. A VM should always point at a
specific cataloged version.

## Channels

Use these lifecycle channels:

```text
stable        validated image used by normal VMs
candidate     newly built image awaiting validation
experimental  PoC image or image for one-off testing
```

## Retention

`spec.retention.deleteAfter` controls when an object is eligible for deletion
from Garage.

```text
deleteAfter: never       keep indefinitely
deleteAfter: 2026-07-04  eligible for deletion on or after this UTC date
```

Deletion is not automatic by default. Run the `Prune Kairos images` workflow in
dry-run mode first, review the objects, then run it with `dry_run=false` only
when deletion is intended.
