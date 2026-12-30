#!/usr/bin/env bash
# Save an etcd snapshot from the first control plane that answers.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="${BACKUP_DIR:-$HOME/backups/etcd}"
keep=14
nodes=(192.168.11.10 192.168.11.3 192.168.11.11)
umask 077
mkdir -p "$dir"
file="$dir/etcd-$(date +%Y%m%d-%H%M%S).db.zst"
trap 'rm -f "$file.part" "$file.raw"' EXIT

# talosctl checks the snapshot after the download and fails if it is damaged.
saved=
for node in "${nodes[@]}"; do
	if timeout 120 talosctl --talosconfig .local/plain-talos-rebuild/talosconfig \
		-e "$node" -n "$node" etcd snapshot "$file.raw"; then
		saved="$node"
		break
	fi
	echo "no snapshot from $node" >&2
	rm -f "$file.raw"
done
[[ -n "$saved" ]] || exit 1
zstd -q -T2 "$file.raw" -o "$file.part"
zstd -q -t "$file.part"
mv "$file.part" "$file"
echo "saved $file from $saved ($(stat -c %s "$file") bytes)"

# Names sort by date. Only this script's files are removed.
find "$dir" -maxdepth 1 -type f -name 'etcd-????????-??????.db.zst' | sort -r | tail -n +$((keep + 1)) | xargs -r -d '\n' rm --
