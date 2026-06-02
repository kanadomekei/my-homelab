# Recovery Notes

## PXE Boot Assets

The current PXE HTTP root is:

```text
/home/kanadome/cozystack-pxe
```

The current boot script points to:

```text
http://192.168.11.9:8080/kernel-amd64
http://192.168.11.9:8080/initramfs-metal-amd64.xz
```

PXE services observed during setup:

- `dnsmasq` container for proxy DHCP/TFTP
- Python HTTP server on port `8080`

These services are only needed while PXE booting or reinstalling nodes. Keep them stopped during normal operation to avoid accidental network boots.

The normal, post-install Talos settings use:

```yaml
installWipe: false
```

Do not set `installWipe: true` unless intentionally rebuilding nodes and accepting disk wipe risk.

## Reinstall Flow

The Talos reinstall flow used for this cluster:

1. Ensure PXE services are running.
2. Render talm configs from `home-server/bootstrap/talm`.
3. Reset nodes with `--wipe-mode all --reboot`.
4. PXE boot nodes into Talos maintenance mode.
5. Apply talm node configs with `-i`.
6. Bootstrap the control plane.
7. Retrieve kubeconfig.
8. Install Cozystack installer.
9. Apply Cozystack platform config from `home-server/bootstrap/cozystack`.
10. Create MetalLB pool, LINSTOR storage pools, and StorageClasses.

## Commands

```bash
talm template -I -f nodes/node1.yaml -f nodes/node2.yaml -f nodes/node3.yaml \
  --talos-version v1.12.6 \
  --kubernetes-version v1.34.3

talm apply -i -f nodes/node1.yaml --skip-resource-validation --skip-drift-preview \
  --talos-version v1.12.6 \
  --kubernetes-version v1.34.3

talm bootstrap -f nodes/node1.yaml
talm kubeconfig -f nodes/node1.yaml --force
```

Use the per-node `talm apply` command for `node2.yaml` and `node3.yaml` as well.

Run the `talm` commands from:

```bash
cd /home/kanadome/my-cozystack/home-server/bootstrap/talm
```
