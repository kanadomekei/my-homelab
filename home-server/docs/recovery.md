# Recovery

## PXE Root

The PXE helper scripts default to:

```text
/home/kanadome/plain-talos-pxe
```

Override with `PXE_ROOT` when needed.

## Reinstall Flow

1. Start the PXE HTTP/TFTP helpers.
2. Boot the target node through PXE.
3. Select the matching plain Talos install entry.
4. Wait for the node to boot Talos.
5. Verify with `talosctl` and `kubectl`.

## Local Generated Files

Plain Talos generated configs live under:

```text
.local/plain-talos-rebuild/
```

These files may contain Talos PKI and kubeconfig material. Do not commit them.
