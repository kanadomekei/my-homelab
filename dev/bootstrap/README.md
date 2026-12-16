# Bootstrap

This directory contains files used for initial cluster creation, reinstall, or
disaster recovery.

- `plain-talos/`: Plain Talos + Rook/Ceph bootstrap plan and cluster profile.
- `pxe/`: iPXE/Talos network boot helpers for destructive reinstall work.
- `cloudflare/`: Intended Cloudflare account settings applied with `cf`, such
  as the R2 `home-lab-backup` lifecycle rules.

Treat these files as rebuild inputs. Do not apply destructive Talos operations
unless the recovery plan explicitly calls for it.
