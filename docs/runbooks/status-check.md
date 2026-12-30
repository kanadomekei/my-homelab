# Status Check

```bash
nix develop -c scripts/ops/status-check.sh daily
nix develop -c scripts/ops/status-check.sh weekly
```

Every line is a pass or a failure, and the script fails if one of them fails.
The weekly run adds public endpoints, Cloudflare, and the dates of restore drills.
Alerts are also visible at `https://prometheus.kanadome.com/alerts`.

## What To Do

| Failure | Next step |
| --- | --- |
| Node not ready | `kubectl describe node <node>`; `talosctl -n <ip> dmesg`; `talosctl -n <ip> service`. If it does not answer at all, restart it by hand |
| Unhealthy Pods | `kubectl -n <ns> describe pod <pod>` and `kubectl -n <ns> logs <pod>` |
| Flux unit suspended or not ready | `flux get all -A --status-selector ready=false` |
| Ceph not healthy | `kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph health detail`. Do not restart a second node until this is `HEALTH_OK` |
| Vault sealed | [vault-manual-unseal.md](vault-manual-unseal.md) |
| Velero backup failed | `velero backup describe <name> --details`, `velero backup logs <name>` |
| No etcd, Vault or Open WebUI backup on the PC | `systemctl --user status etcd-backup vault-backup open-webui-backup` |
| VM does not accept SSH | `kubectl -n vm-workloads get vm,vmi,pods`, then the console in [virtualization.md](../reference/virtualization.md) |
| Public name without a login page | Check its Access application **first**: it may be open to anyone |

After any restart of `talos-70c40`, `talos-1bf2c` or `talos-e39bb`, check Vault:
a restarted member is always sealed.
