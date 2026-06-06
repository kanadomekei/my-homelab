#!/usr/bin/env bash
set -euo pipefail

pxe_root="${PXE_ROOT:-/home/kanadome/plain-talos-pxe}"
port="${PXE_HTTP_PORT:-8080}"

exec python3 -m http.server "${port}" --bind 0.0.0.0 --directory "${pxe_root}"
