# Storage Runbook

## Create LINSTOR Pools

The current setup uses the raw Talos partition:

```text
/dev/disk/by-partlabel/r-linstor-data
```

Create a ZFS pool named `data` on each node:

```bash
kubectl exec -n cozy-linstor deploy/linstor-controller -- \
  linstor physical-storage create-device-pool zfs \
  --pool-name data \
  --storage-pool data \
  talos-1bf2c /dev/disk/by-partlabel/r-linstor-data

kubectl exec -n cozy-linstor deploy/linstor-controller -- \
  linstor physical-storage create-device-pool zfs \
  --pool-name data \
  --storage-pool data \
  talos-70c40 /dev/disk/by-partlabel/r-linstor-data

kubectl exec -n cozy-linstor deploy/linstor-controller -- \
  linstor physical-storage create-device-pool zfs \
  --pool-name data \
  --storage-pool data \
  talos-e39bb /dev/disk/by-partlabel/r-linstor-data
```

## Apply StorageClasses

```bash
kubectl apply -f home-server/bootstrap/cozystack/linstor-storageclasses.yaml
```
