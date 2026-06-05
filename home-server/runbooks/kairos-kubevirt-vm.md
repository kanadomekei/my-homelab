# Kairos KubeVirt VM

This runbook records the Kairos + KubeVirt direction for immutable VM
experiments.

## Goal

Use Kairos for VMs that behave more like immutable container images:

```text
Build Kairos OS image
  -> import as KubeVirt disk
  -> run as VM
  -> upgrade OS with kairos-agent from an image artifact
  -> rollback by booting the fallback image
```

This is separate from the normal Cozystack `VMInstance` path.

## Current Recommendation

Use KubeVirt manifests directly for Kairos VMs:

```text
DataVolume
VirtualMachine
Tailscale Service
```

Template:

```text
home-server/apps/vm/templates/kairos-kubevirt-private-ssh.yaml
```

GitHub Actions workflow:

```text
.github/workflows/create-kairos-private-ssh-vm.yaml
.github/actions/create-kairos-vm/action.yaml
home-server/scripts/render-kairos-vm.sh
```

Current standard validation VM manifest:

```text
home-server/apps/vm/generated/kairos-internal-01.yaml
```

Do not use Cozystack `VMInstance` for the initial Kairos production template.
The direct KubeVirt manifest keeps the bootloader and firmware settings visible
and GitOps-managed.

## Why Not Cozystack VMInstance First

The PoC found that Kairos UEFI images need this KubeVirt setting:

```yaml
firmware:
  bootloader:
    efi:
      secureBoot: false
```

Cozystack `VMInstance` can create and manage normal VMs, but it does not expose
all low-level KubeVirt firmware fields. In the PoC, the VM only booted after
patching the generated KubeVirt `VirtualMachine` directly.

That direct patch is not a good long-term GitOps boundary because the desired
state is not fully represented in the Git manifest that created the VM.

## Current Standard

Confirmed:

- Kairos raw/qcow2 image can be built with AuroraBoot.
- The image can be imported into the cluster as a disk.
- A KubeVirt VM can boot the image when UEFI is enabled and Secure Boot is off.
- SSH access works through a Tailscale `LoadBalancer` Service.
- `kairos-agent --version` works inside the VM.
- The standard VM user is `kairos`.
- SSH public keys are injected per VM, not baked into the shared image.

Current standard values:

```text
image_name: ubuntu
image_version: 24.04-v3.7.2-k8s-internal.6
container_image: quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.2
user: kairos
access: Tailscale SSH
```

Current validation VM:

```text
host: kairos-internal-01.taild5011b.ts.net
user: kairos
kairos-agent: v2.26.0
import: internal Garage Service URL
```

Recommended production-style names:

```text
kairos-dev-01
kairos-lab-01
kairos-build-01
```

Use lowercase DNS-label names. The name is used in Kubernetes resources and as
the Tailscale hostname unless `tailscale_hostname` is overridden.

Connection:

```bash
ssh -i ~/.ssh/id_ed25519 kairos@kairos-internal-01.taild5011b.ts.net
```

Verify:

```bash
ssh -i ~/.ssh/id_ed25519 kairos@kairos-internal-01.taild5011b.ts.net \
  'id && kairos-agent --version'
```

If the VM disk is deleted and recreated, the SSH host key changes. Remove the
old local host key before reconnecting:

```bash
ssh-keygen -f ~/.ssh/known_hosts -R kairos-internal-01.taild5011b.ts.net
```

For a newly generated VM, replace the hostname:

```bash
ssh-keygen -f ~/.ssh/known_hosts -R <name>.taild5011b.ts.net
```

## Initial Boot Entry Note

Some Kairos qcow2 images can boot into the recovery entry on the first VM start.
This is an image/bootloader behavior, not a KubeVirt or Tailscale failure.

Symptoms inside the VM:

```text
boot: recovery_boot
hostname: cos-recovery
/home: overlay
COS_PERSISTENT: not mounted
```

Current policy:

```text
Do not auto-fix this in cloud-init for now.
Treat it as a first-boot normalization step.
```

Standard normalization:

```bash
HOST=<name>.taild5011b.ts.net \
  SSH_KEY=~/.ssh/id_ed25519 \
  bash home-server/scripts/normalize-kairos-first-boot.sh
```

After reconnecting, verify:

```bash
ssh -i ~/.ssh/id_ed25519 kairos@<name>.taild5011b.ts.net \
  'sudo kairos-agent state | sed -n "/^boot:/p;/kairos:/,/^[^ ]/p"'
```

Expected:

```text
boot: active_boot
```

Do not reintroduce automatic `bootentry --select cos && reboot` unless image
build testing shows it is deterministic and does not make first SSH access
flaky.

## Earlier PoC Result

The first successful PoC used `kairos-poc-ssh`. It validated:

- SSH access through Tailscale.
- `kairos-agent --version` inside the VM.
- `kairos-agent upgrade` works with a Docker archive artifact.
- Booting the fallback entry returns to the previous passive image.

Observed earlier PoC state:

```text
host: kairos-poc-ssh.taild5011b.ts.net
user: kairos
boot: active_boot
kairos-agent: v2.29.1
```

Cleanup completed:

- Removed the failed `kairos-poc` VM, disk, and Tailscale Service.
- Removed the old `kairos-poc-ssh` VM after the Ubuntu template became the
  standard validation path.
- Removed the Hadron test VM `test-kairos-vm-01` because SSH service startup
  was unreliable in that image.
- Removed the old `test-ubuntu-kairos-01` validation VM because it was created
  before DataVolume imports switched to the internal Garage Service URL.

Migration note:

The old `kairos-poc-ssh` was originally created through Cozystack `VMDisk` and
`VMInstance`, then patched at the KubeVirt `VirtualMachine` layer to disable
Secure Boot. That path is no longer the standard. New Kairos VMs should use the
direct KubeVirt workflow and the Ubuntu image defaults.

## Image Build Notes

The standard disk image is built with AuroraBoot and a Kairos Ubuntu image.

Important image build choices:

```text
disk.efi=true
disk.size=8192
container_image=quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.2
```

The Kairos cloud-config should be embedded into the image. It should create the
`kairos` user and enable `sshd`. Per-VM SSH keys are injected by the VM
manifest.

The production-oriented build workflow is:

```text
.github/workflows/build-kairos-image.yaml
home-server/scripts/build-kairos-image.sh
home-server/scripts/upload-kairos-image.sh
home-server/scripts/render-kairos-image-catalog.sh
home-server/scripts/promote-kairos-image.sh
home-server/scripts/prune-kairos-images.sh
```

Current execution location:

```text
GitHub-hosted Actions runner
  -> AuroraBoot
  -> qcow2 build
  -> upload through https://garage.kanadome.com
  -> catalog PR
```

Preferred future direction:

```text
Kubernetes-hosted builder
  -> AuroraBoot
  -> qcow2 build
  -> upload through http://garage.garage:3900
  -> catalog PR
```

The recommended migration path is to first run the existing GitHub Actions
workflow on a self-hosted runner inside Kubernetes. This keeps the current
GitHub Actions button UI and PR creation flow while moving the heavy build and
Garage upload into the cluster.

Build execution options:

| Option | Summary | Fit |
| --- | --- | --- |
| GitHub Actions self-hosted runner in K8s | Same workflow UI, but build/upload run in-cluster. | Current standard. |
| GitHub-hosted runner | Fallback setup. Simple, but upload reaches Garage through the public URL. | Good for emergency fallback. |
| Kubernetes Job | Direct K8s-native build job. | Good if GitHub Actions UI becomes less important. |
| Argo Workflows / Tekton | Full K8s-native pipeline system. | Better later, once build requirements stabilize. |

As of 2026-06-05, the `Build Kairos image` workflow defaults to the Kubernetes
self-hosted runner scale set `kairos-k8s`. With `run_location=k8s-self-hosted`
and `garage_endpoint_url=auto`, upload uses the internal Garage Service URL
while the catalog still records `https://garage.kanadome.com` as the public
inspection URL.

The non-applied Kubernetes Job PoC lives in:

```text
home-server/images/kairos/k8s-build/
```

Use it only as an operator-run experiment. It requires a privileged pod and
uploads to:

```text
http://garage.garage:3900
```

Promotion and pruning:

```text
Build Kairos image
  -> catalog PR as candidate/experimental/stable
  -> validation VM
  -> Promote Kairos image PR
  -> optional Prune Kairos images dry-run
  -> explicit prune when expired objects are safe to delete
```

Security note: AuroraBoot disk builds usually need strong privileges such as
`privileged` containers, Docker access, loop/qemu tooling, and enough temporary
disk space. Treat the builder as a high-trust workload. Prefer a dedicated
namespace, dedicated ServiceAccount, and eventually dedicated/tainted nodes for
builder pods.

The base cloud-config is:

```text
home-server/images/kairos/cloud-config/base.yaml
```

SSH public keys are not baked into the shared image. They are injected per VM
through KubeVirt `accessCredentials` and cloud-init.

The imported disk should be provided to CDI through Garage S3:

```yaml
apiVersion: cdi.kubevirt.io/v1beta1
kind: DataVolume
metadata:
  annotations:
    cdi.kubevirt.io/storage.bind.immediate.requested: "true"
spec:
  contentType: kubevirt
  source:
    s3:
      url: http://garage.garage:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
      secretRef: garage-kairos-cdi-s3-credentials
```

The CDI Secret must exist in the same namespace as the DataVolume and must use
the key names `accessKeyId` and `secretKey`.

## Image Catalog And Version Management

Kairos image versions are managed as immutable Garage objects plus catalog
metadata in Git:

```text
home-server/images/kairos/catalog/<image-name>-<safe-version>.yaml
```

The current standard catalog entry is:

```text
home-server/images/kairos/catalog/ubuntu-24-04-v3-7-2-k8s-internal-6.yaml
```

The catalog records:

```text
image name/version
Garage object key
public Garage URL
internal DataVolume import URL
SHA256 checksum
qcow2 size
source container image
channel: stable | candidate | experimental
retention.deleteAfter
```

The VM creation workflow resolves the catalog from `image_name` and
`image_version`. The generated VM PR includes the public Garage URL, the
internal DataVolume import URL, and SHA256. The generated manifest stores both
URLs, the object key, checksum, and catalog path as annotations.

Use this naming convention for Garage objects:

```text
s3://kairos-images/kairos/<image_name>/<image_version>/<image_name>-<image_version>.qcow2
s3://kairos-images/kairos/<image_name>/<image_version>/SHA256SUMS
```

Do not overwrite a mutable `latest.qcow2` for VM manifests. Every VM should
point at a specific version.

Recommended retention:

```text
stable:       retention_days=0    # no automatic expiry
candidate:    retention_days=180
experimental: retention_days=30
```

Check expired images without deleting:

```bash
DRY_RUN=true bash home-server/scripts/prune-kairos-images.sh
```

Delete expired Garage objects only after reviewing dry-run output:

```bash
DRY_RUN=false bash home-server/scripts/prune-kairos-images.sh
```

The GitHub Actions workflow `Prune Kairos images` wraps the same script and is
dry-run by default.

## Image Artifact Location

The earlier PoC disk was imported from a temporary LAN HTTP server:

```text
http://192.168.11.9:18081/kairos-poc-ssh.qcow2
```

That URL is not suitable for production and is no longer the standard path.

Current production-oriented path:

```text
Garage bucket: kairos-images
  -> versioned Kairos qcow2/raw objects
  -> http://garage.garage:3900/kairos-images/<object>
  -> CDI DataVolume S3 import
  -> GitOps DataVolume source URL points at the selected versioned object
```

Why Garage is the preferred first path:

- image artifacts stay inside the home cluster by default;
- large qcow2/raw artifacts fit object storage better than Git;
- image versions can be kept as immutable objects;
- upload/download credentials can be kept in SOPS;
- the same object store can later support other internal platform artifacts;
- it reduces dependency on external cloud object storage for VM lifecycle.

Garage tradeoffs:

- Garage adds another stateful service that needs backup and monitoring;
- initial cluster layout and bucket/key creation are manual operational steps;
- tenant namespaces need explicit Cilium egress policy to reach the `garage`
  namespace service;
- storage capacity must be planned because qcow2/raw artifacts can be large.

Suggested object naming:

```text
s3://kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
s3://kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/SHA256SUMS
```

Catalog entry:

```text
home-server/images/kairos/catalog/ubuntu-24-04-v3-7-2-k8s-internal-6.yaml
```

Validated object:

```text
image:  ubuntu 24.04-v3.7.2-k8s-internal.6
url:    http://garage.garage:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
size:   1542586368 bytes
sha256: d5ef1d0bec4718c6e9c77c37699c65d57f1f40894b1a8aa22d14f3ea3a7ff8af
```

Use immutable versioned paths. Avoid overwriting `latest.qcow2` for production
VMs because it makes rebuilds non-reproducible.

Cloudflare R2 remains a good off-cluster copy or disaster-recovery target, but
it is no longer the primary artifact location in this design.

## Image Import Network Policy

Long-term policy:

```text
Do not depend on Cloudflare Tunnel for internal Kairos image import.
```

Reasoning:

- Kairos qcow2 images are internal platform artifacts, not public web apps.
- Importing from the VM namespace to Garage should not leave the cluster and
  return through Cloudflare when an internal path is available.
- Internal-only import avoids coupling VM lifecycle to Cloudflare Tunnel
  availability.

Previous compatibility path:

```text
tenant-root DataVolume
  -> https://garage.kanadome.com/kairos-images/<object>
  -> Cloudflare Tunnel
  -> Traefik
  -> Garage S3
```

This path was accepted as a temporary compatibility path before the internal
egress policy was validated.

Current target path:

```text
vm namespace DataVolume
  -> http://garage.garage:3900/kairos-images/<object>
  -> Garage S3
```

This requires a GitOps-managed Cilium egress policy in the namespace that owns
the DataVolume:

```text
home-server/gitops/garage/vm-egress-policy.yaml
home-server/gitops/garage/tenant-root-egress-policy.yaml  # legacy validation VMs
```

Keep `https://garage.kanadome.com` in the catalog as the public inspection URL
for humans and off-cluster checks. Use `internalImportURL` for the DataVolume.

## Internal Import Validation

Validated on 2026-06-05 with a real generated VM in the dedicated `vm`
namespace:

```text
commit:    80d0cdb Add vm namespace Kairos replacement
manifest:  home-server/apps/vm/generated/kairos-vm-01.yaml
namespace: vm
DataVolume: vm-disk-kairos-vm-01-root
VM:         vm-instance-kairos-vm-01
Service:    kairos-vm-01-tailscale
SSH host:   kairos-vm-01.taild5011b.ts.net
result:     DataVolume Succeeded 100%, VM Ready, SSH OK
boot:       active_boot
```

Validated import path:

```text
vm DataVolume
  -> http://garage.garage:3900/kairos-images/<object>
  -> Garage S3
  -> CDI import
  -> Succeeded 100%
```

The older `tenant-root/kairos-internal-01` VM also validated internal import,
but it predates the namespace split. Treat it as a legacy cleanup candidate
after replacement VMs in `vm` are confirmed.

Baseline without an additional egress policy:

```text
namespace pod without egress policy -> http://garage.garage:3900
result: timeout
```

Equivalent GitOps policy used for namespace egress:

```yaml
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: allow-garage-kairos-image-import
  namespace: vm
spec:
  endpointSelector: {}
  egress:
    - toEndpoints:
        - matchLabels:
            k8s:io.kubernetes.pod.namespace: kube-system
            k8s-app: kube-dns
      toPorts:
        - ports:
            - port: "53"
              protocol: UDP
            - port: "53"
              protocol: TCP
    - toEndpoints:
        - matchLabels:
            k8s:io.kubernetes.pod.namespace: garage
            app.kubernetes.io/name: garage
      toPorts:
        - ports:
            - port: "3900"
              protocol: TCP
```

After DNS and Garage egress allows were present in the target namespace, generated
DataVolumes imported the current Ubuntu Kairos qcow2 successfully from:

```text
http://garage.garage:3900/kairos-images/kairos/ubuntu/24.04-v3.7.2-k8s-internal.6/ubuntu-24.04-v3.7.2-k8s-internal.6.qcow2
```

Important validation finding:

```text
Do not add a restrictive Garage-side ingress policy unless it also allows
Garage-to-Garage traffic.
```

A temporary Garage namespace ingress policy that allowed only one client
namespace to `garage:3900` caused Garage to lose quorum because Garage pods also
need to communicate with each other. The minimal successful validation path was
client namespace egress allow only, while leaving Garage namespace ingress
unrestricted.

Implementation note:

- catalog entries keep `url` for the public Garage URL;
- catalog entries also provide `internalImportURL`;
- the generated DataVolume uses `internalImportURL`;
- the generated PR shows both URLs so reviewers can tell whether Cloudflare is
  involved in the actual import path.

## Upgrade Flow

Preferred production-style flow is to upgrade from a reachable OCI image:

```bash
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent upgrade --source oci:quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.2'
```

Then select the active boot entry for the next boot:

```bash
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent bootentry --select cos'
```

Reboot and verify:

```bash
ssh kairos@<vm>.taild5011b.ts.net 'sudo reboot'
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent state | sed -n "/^boot:/p;/kairos:/,/^[^ ]/p"'
```

Expected:

```text
boot: active_boot
kairos:
    flavor: ubuntu
    version: <target-version>
```

Docker archive upgrade is also supported, but the VM needs enough writable
space for the archive. The earlier 10Gi PoC disk only had about 1.1Gi writable
persistent space, so a 1.4Gi Docker archive could not be copied into `/home`.

```bash
docker build -t kairos-upgrade-poc:docker-archive .
docker save kairos-upgrade-poc:docker-archive -o kairos-upgrade-poc.docker.tar
scp kairos-upgrade-poc.docker.tar kairos@<vm>.taild5011b.ts.net:/home/kairos/
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent upgrade --source ocifile:/home/kairos/kairos-upgrade-poc.docker.tar'
```

For archive-based testing, either increase the VM disk size or provide the
archive through a reachable OCI registry/object store path instead of copying it
into `/home`.

## Historical Upgrade / Rollback Result

Historical result verified on `test-ubuntu-kairos-01`, which has since been
deleted after the internal Garage import path was validated:

```text
initial:
  boot: active_boot
  kairos.version: v3.7.2

upgrade command:
  sudo kairos-agent upgrade --source oci:quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.1

after reboot:
  boot: active_boot
  kairos.version: v3.7.1
```

The upgrade process moved the previous active image to `passive.img` and placed
the new image at `active.img`.

## Rollback Flow

Select the fallback entry for the next boot:

```bash
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent bootentry --select fallback'
```

Reboot and verify:

```bash
ssh kairos@<vm>.taild5011b.ts.net 'sudo reboot'
ssh kairos@<vm>.taild5011b.ts.net 'sudo kairos-agent state | sed -n "/^boot:/p"'
```

Expected:

```text
boot: passive_boot
```

Verified rollback result:

```text
after fallback reboot:
  boot: passive_boot
  kairos.version: v3.7.2
```

After verifying rollback, restore the desired active image before leaving the VM
in service:

```bash
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent upgrade --source oci:quay.io/kairos/ubuntu:24.04-core-amd64-generic-v3.7.2'
ssh kairos@<vm>.taild5011b.ts.net \
  'sudo kairos-agent bootentry --select cos && sudo reboot'
```

Final verified state from that historical test:

```text
boot: active_boot
kairos.version: v3.7.2
next_entry:
```

## Option Comparison

### Option A: Kairos KubeVirt Preference

Create a KubeVirt `VirtualMachineClusterPreference` for Kairos and continue to
use Cozystack `VMInstance` if it can reference that preference cleanly.

Benefits:

- Keeps the VM creation experience closer to Cozystack.
- Reuses the existing Cozystack VM abstraction.
- Could reduce repeated firmware/device settings.

Costs:

- Depends on whether Cozystack exposes or accepts the needed preference.
- May require customizing Cozystack application definitions.
- Still hides some KubeVirt behavior behind another abstraction.
- Future Cozystack updates may affect the integration.

### Option B: Direct KubeVirt Manifest

Manage Kairos VMs as `DataVolume`, `VirtualMachine`, and `Service` manifests.

Benefits:

- All boot, firmware, disk, and network settings are explicit.
- Best GitOps fit for immutable VM experiments.
- Avoids depending on Cozystack fields that are not exposed.
- Easier to reason about upgrade and rollback behavior.

Costs:

- Less integrated with the Cozystack VM UI.
- More YAML must be owned by this repository.
- Some Cozystack VM conveniences are not used.

Current choice:

```text
Use Option B first.
```

Once the KubeVirt direct template is stable, a Kairos preference or UI wrapper
can be added later.

## Open Items

- Decide whether Kairos VMs should use only private SSH or also private/public
  HTTP templates.
