# Plain Talos PXE bootstrap

This directory contains the reproducible PXE pieces for the destructive
plain Kubernetes rebuild.

The runtime PXE HTTP/TFTP root is:

```text
/home/kanadome/plain-talos-pxe
```

The repository intentionally does not store these files:

- `kernel-amd64`
- `initramfs-metal-amd64.xz`
- per-node Talos machine configs

The kernel and initramfs are large upstream release artifacts. The per-node
Talos machine configs include cluster secrets and PKI, so they stay under
`.local/plain-talos-rebuild/` and are ignored by git.

## Node mapping

| Node | Role | IP | PXE MAC | Config URL |
| --- | --- | --- | --- | --- |
| `talos-70c40` | control-plane | `192.168.11.10` | `1c:83:41:29:9b:e1` | `http://192.168.11.9:8080/talos-70c40-controlplane.yaml` |
| `talos-1bf2c` | worker | `192.168.11.3` | `84:47:09:66:b8:f8` | `http://192.168.11.9:8080/talos-1bf2c-worker.yaml` |
| `talos-e39bb` | worker | `192.168.11.11` | `84:47:09:66:b4:eb` | `http://192.168.11.9:8080/talos-e39bb-worker.yaml` |

`boot.ipxe` automatically selects the correct Talos config from `${net0/mac}`.
Unknown MAC addresses drop to a menu and then to an iPXE shell by default.

## Prepare PXE root

Run from the repository root:

```bash
home-server/bootstrap/pxe/sync-pxe-root.sh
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
home-server/bootstrap/pxe/start-pxe-services.sh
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
4. `boot.ipxe` selects a per-node config by MAC.
5. Talos boots with `talos.config=...` and installs to `/dev/nvme0n1`.
6. Bootstrap the control plane with the generated talosconfig.

The served Talos configs use `machine.install.wipe: true` for this rebuild.
Do not reuse them for non-destructive maintenance.
