#!/usr/bin/env bash
# Save an etcd snapshot of the home-cloud control plane.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="${BACKUP_DIR:-$HOME/backups/etcd}"
keep=14
node=192.168.11.10
umask 077
mkdir -p "$dir"
file="$dir/etcd-$(date +%Y%m%d-%H%M%S).db.zst"
trap 'rm -f "$file.part" "$file.raw"' EXIT

# talosctl checks the snapshot after the download and fails if it is damaged.
timeout 300 talosctl --talosconfig .local/plain-talos-rebuild/talosconfig \
  -e "$node" -n "$node" etcd snapshot "$file.raw"
zstd -q -T2 "$file.raw" -o "$file.part"
zstd -q -t "$file.part"
mv "$file.part" "$file"
echo "saved $file ($(stat -c %s "$file") bytes)"

# Names sort by date. Only this script's files are removed.
find "$dir" -maxdepth 1 -type f -name 'etcd-????????-??????.db.zst' | sort -r | tail -n +$((keep + 1)) | xargs -r -d '\n' rm --
