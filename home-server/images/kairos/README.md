# Kairos Images

This directory records Kairos image artifacts built for KubeVirt VMs.

The image build workflow uploads qcow2 images to Garage and opens a pull request
with a catalog entry under `catalog/`.

The catalog is intentionally not applied to Kubernetes. It is Git metadata for
reviewing which immutable image artifacts exist and which Garage object URL a VM
manifest should reference.
