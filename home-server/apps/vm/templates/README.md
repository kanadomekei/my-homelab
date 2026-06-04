# VM Templates

These templates are examples for GitOps-managed VMs.

They are intentionally not referenced from `../kustomization.yaml`. Copy them or
generate concrete manifests into `../generated/`, then include those generated
files from `../kustomization.yaml` through a pull request.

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
| `vm-private-ssh.yaml` | Create a VM and expose SSH through a Tailscale LoadBalancer Service. |
| `vm-private-http.yaml` | Create a VM and expose HTTP privately through Traefik websecure. |
| `vm-public-http.yaml` | Create a VM and expose HTTP publicly through Cloudflare Tunnel and Traefik. |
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
  `http://garage.garage.svc.cozy.local:3900/kairos-images/...`.

Do not bake personal SSH public keys into the shared image. Inject them per VM
through the generated manifest.

For Garage-backed CDI imports, keep these details:

- the DataVolume needs `cdi.kubevirt.io/storage.bind.immediate.requested: "true"`
  with the `replicated` StorageClass;
- the CDI Secret must exist in the VM namespace as
  `garage-kairos-cdi-s3-credentials`;
- `tenant-root` must be allowed to egress to Garage pods on `3900/TCP`;
- keep `https://garage.kanadome.com` as the catalog/public inspection URL, but
  use the internal Garage Service URL for the DataVolume import.
