# Apps

Tenant-facing Cozystack application resources live here and are managed by
Argo CD.

- `vm/`: VM instances and VM disks.
- `databases/`: Database application resources.
- `storage/`: Bucket and storage application resources.
- `networking/`: Tenant networking resources and smoke tests.

Keep destructive pruning disabled for persistent resources unless deletion is
intentional and documented.
