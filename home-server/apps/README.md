# Apps

Tenant-facing Cozystack application resources live here and are managed by
Argo CD.

- `vm/`: VM instances and VM disks.
- `databases/`: Database application resources.
- `storage/`: Bucket and storage application resources.
- `networking/`: Tenant networking resources and smoke tests.

The VM app uses pruning, but Cozystack VM custom resources may still require
explicit cleanup after reviewed `Delete VM` pull requests. Keep destructive
pruning disabled for other persistent resources unless deletion is intentional
and documented.
