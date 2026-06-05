# VM Templates

These templates are examples for GitOps-managed VMs.

They are intentionally not referenced from `../kustomization.yaml`. Copy them or
generate concrete manifests into `../generated/`, then include those generated
files from `../kustomization.yaml` through a pull request.

New VM work should use direct KubeVirt manifests. Cozystack `VMDisk` and
`VMInstance` templates have been removed from this directory and should not be
used for new VMs.

The standard namespace for new VM resources is `vm`. Any VM resources that
remain in `tenant-root` are legacy validation resources and should be recreated
in `vm` before deletion.

## Common Rules

All generated resources should include these labels:

```yaml
kanadome.com/managed-by: home-platform
kanadome.com/owner: <owner>
kanadome.com/purpose: <purpose>
kanadome.com/expires-at: <yyyy-mm-dd>
kanadome.com/exposure: <none|private-ssh|private-http|public-http>
```

Hostname rules:

- Public VM HTTP: `<name>.kanadome.com`
- Private VM HTTP: `<name>.internal.kanadome.com`
- Private SSH: Tailscale hostname only

Public exposure should always be reviewed before merge.

## Templates

| Template | Purpose |
| --- | --- |
| `kairos-kubevirt-private-ssh.yaml` | Create an immutable Kairos VM directly with KubeVirt `DataVolume` and `VirtualMachine`, bypassing Cozystack `VMInstance`. |

## Kairos Direct KubeVirt Template

Use `kairos-kubevirt-private-ssh.yaml` for Kairos immutable VM experiments.

This template intentionally does not use Cozystack `VMDisk` or `VMInstance`.
Kairos needs explicit UEFI settings, especially:

```yaml
firmware:
  bootloader:
    efi:
      secureBoot: false
```

The Kairos disk image should be built separately with AuroraBoot and embedded
Kairos cloud-config. At minimum, the image should:

- use `disk.efi=true`;
- enable and start `sshd`;
- be uploaded to the `kairos-images` Garage bucket and imported by CDI through
  `http://garage.garage:3900/kairos-images/...`.

Do not bake personal SSH public keys into the shared image. Inject them per VM
through the generated manifest.

For Garage-backed CDI imports, keep these details:

- the DataVolume needs `cdi.kubevirt.io/storage.bind.immediate.requested: "true"`
  with the `ceph-block` StorageClass;
- the CDI Secret must exist in the VM namespace as
  `garage-kairos-cdi-s3-credentials`;
- the VM namespace must be allowed to egress to CoreDNS on `53/TCP,UDP` and
  Garage pods on `3900/TCP`;
- keep `https://garage.kanadome.com` as the catalog/public inspection URL, but
  use the internal Garage Service URL for the DataVolume import. Do not hardcode
  the cluster DNS suffix in new VM manifests.
