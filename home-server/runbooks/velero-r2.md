# Velero + Cloudflare R2

Velero is installed by Flux in the `velero` namespace and stores backups in
Cloudflare R2.

## R2 Backup Location

- Bucket: `home-lab-backup`
- Endpoint: `https://cbe99eea7a3062601170e6b35dcb630d.r2.cloudflarestorage.com`
- Prefix: `home-cloud`
- Region: `auto`
- S3 path style: enabled

The R2 access key is stored as a SOPS-encrypted Secret:

```text
home-server/secrets/velero/velero-r2-credentials.enc.yaml
```

## Status

```bash
kubectl get helmrelease -n velero velero
kubectl get pods -n velero
kubectl get backupstoragelocation -n velero
kubectl get schedules -n velero
```

## Manual Backup

```bash
velero backup create manual-$(date +%Y%m%d-%H%M%S) \
  --storage-location default \
  --default-volumes-to-fs-backup
```

## Notes

- Cloudflare R2 public access is not required.
- Cloudflare R2 CORS is not required for Velero.
- The R2 token should be scoped to the `home-lab-backup` bucket with object
  read/write/delete permissions.
- `snapshotsEnabled` is disabled because R2 is used as S3-compatible object
  storage, not as a CSI volume snapshot provider.
