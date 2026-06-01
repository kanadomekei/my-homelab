# Next Steps

## Recommended Order

1. Keep this folder committed and backed up.
2. Verify dashboard login after any Cozystack platform update.
3. Add the 2.5Gbps storage network (`10.0.0.0/24`) if storage replication traffic should be isolated.
4. Add Tailscale only after the LAN-only cluster is stable.
5. Create a small test app using the `replicated` StorageClass.
6. Test one worker-node reboot and confirm workloads recover.

## 2.5Gbps Storage Network Plan

Current LINSTOR traffic uses `192.168.11.0/24`.

Target:

| Node | Storage IP |
| --- | --- |
| `talos-70c40` | `10.0.0.11/24` |
| `talos-1bf2c` | `10.0.0.12/24` |
| `talos-e39bb` | `10.0.0.13/24` |

Before changing this:

- Confirm physical cabling and switch ports.
- Confirm Talos interface names on every node.
- Apply network changes one node at a time.
- Keep `192.168.11.0/24` as the management network.

