# Plain Talos PXE bootstrap

This directory contains the reproducible PXE pieces for the destructive
plain Kubernetes rebuild.

The runtime PXE HTTP/TFTP root is:

```text
/home/kanadome/plain-talos-pxe
```

The repository intentionally does not store these files:

- `ipxe.efi`
- `vmlinuz-amd64`
- `initramfs-amd64.xz`
- per-node Talos machine configs

The kernel and initramfs are large upstream release artifacts. The per-node
Talos machine configs include cluster secrets and PKI, so they stay under
`.local/plain-talos-rebuild/` and are ignored by git.

## Before the next use

This setup was last used for the June 2026 rebuild and does not work as is:

- The workstation is now `192.168.11.16`; `192.168.11.9` belongs to another
  device. Change it in `boot.ipxe`, `start-pxe-services.sh`, and the arguments
  of the `dnsmasq` container, which has to be recreated.
- `/home/kanadome/plain-talos-pxe` no longer exists. Download the boot files
  listed above again.
- Port 8080 is used by llama-swap. Stop it first, or choose another port in the
  same three places and in `PXE_HTTP_PORT`.
- `talos-1bf2c` and `talos-e39bb` are now control planes. Generate control-plane
  configs for them; the `*-worker.yaml` files and menu entries are from before.
- `talos-70c40` now uses a USB network adapter. Check that its firmware can PXE
  boot from it; otherwise install that node from a USB stick.

## Node mapping

| Node | Role | IP | NIC MAC | Config URL |
| --- | --- | --- | --- | --- |
| `talos-70c40` | control-plane | `192.168.11.10` | `ec:1a:c3:49:99:4c` (USB) | `http://192.168.11.9:8080/talos-70c40-controlplane.yaml` |
| `talos-1bf2c` | control-plane | `192.168.11.3` | `84:47:09:66:b8:f8` | `http://192.168.11.9:8080/talos-1bf2c-worker.yaml` |
| `talos-e39bb` | control-plane | `192.168.11.11` | `84:47:09:66:b4:eb` | `http://192.168.11.9:8080/talos-e39bb-worker.yaml` |

`boot.ipxe` shows a menu. Choose the entry for the node being installed; after 30
seconds without a choice it opens an iPXE shell and installs nothing. The onboard
NIC of `talos-70c40` (`1c:83:41:29:9b:e1`) failed and is no longer used.

## Prepare PXE root

Run from the repository root:

```bash
talos/pxe/sync-pxe-root.sh
```

This copies `boot.ipxe` and generated node configs into
`/home/kanadome/plain-talos-pxe`, validates the configs with `talosctl`, and
prints checks for required PXE assets.

## Runtime services

During PXE boot, keep these running on the workstation at `192.168.11.9`:

- Python HTTP server on `0.0.0.0:8080`
- proxy DHCP/TFTP `dnsmasq`

Recommended command:

```bash
talos/pxe/start-pxe-services.sh
```

This runs the HTTP server as a user systemd transient service and starts the
existing `dnsmasq` container. The `dnsmasq` container is configured to serve
`ipxe.efi` over TFTP and then chain to:

```text
http://192.168.11.9:8080/boot.ipxe
```

Stop both services after the destructive rebuild so normal machine reboots do
not accidentally PXE install again.

```bash
systemctl --user stop plain-talos-pxe-http.service
docker stop dnsmasq
```

## Expected flow

1. Start HTTP and `dnsmasq`.
2. Reboot the physical nodes into PXE.
3. iPXE fetches `boot.ipxe`.
4. Choose the entry for this node in the `boot.ipxe` menu.
5. Talos boots with `talos.config=...` and installs to `/dev/nvme0n1`.
6. Bootstrap the control plane with the generated talosconfig.

The served Talos configs use `machine.install.wipe: true` for this rebuild.
Do not reuse them for non-destructive maintenance.
