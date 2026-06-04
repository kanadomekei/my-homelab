# Apps

Tenant-facing Cozystack application resources live here and are managed by
Argo CD.

- `vm/`: VM instances and VM disks.
- `databases/`: Database application resources.
- `storage/`: Bucket and storage application resources.
- `networking/`: Tenant networking resources and smoke tests.

The VM app uses pruning intentionally so reviewed `Delete VM` pull requests
remove generated VM and root disk resources. Keep destructive pruning disabled
for other persistent resources unless deletion is intentional and documented.
