# Scripts

- `ci/`: checks the repository. `gitops-preflight.sh` runs all of them and is what CI
  runs. The others are its parts.
- `ops/`: acts on the live cluster.
  - `status-check.sh`: is everything healthy?
  - `vm-restore-drill.sh`: prove that the VM backup can be restored.
  - `cloudflare-inventory.py`: compare the public routes with the expected ones.
  - `hyperv-talos-worker.ps1`: manage the optional node on the Windows PC.
- `build/`: builds the NixOS VM image and uploads it to the image catalog.
