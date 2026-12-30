#!/usr/bin/env bash
# Save a Vault Raft snapshot. Its content stays encrypted with the unseal keys.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="${BACKUP_DIR:-$HOME/backups/vault}"
keep=14
export KUBECONFIG="$PWD/.local/plain-talos-rebuild/kube/kubeconfig"
umask 077
mkdir -p "$dir"
file="$dir/vault-$(date +%Y%m%d-%H%M%S).snap"
trap 'rm -f "$file.part"' EXIT

pod="$(kubectl -n vault get pods -l vault-active=true -o name)"
# The login is valid for ten minutes and may only read a snapshot. Its token goes
# through stdin, so it is in no process list.
jwt="$(kubectl -n vault create token vault-backup --duration=10m)"
printf '%s\n' "$jwt" | timeout 120 kubectl -n vault exec -i "$pod" -- sh -ec '
	VAULT_TOKEN="$(vault write -field=token auth/kubernetes/login role=backup jwt=-)"
	export VAULT_TOKEN
	trap "rm -f /tmp/backup.snap" EXIT
	vault operator raft snapshot save /tmp/backup.snap >&2
	cat /tmp/backup.snap
' >"$file.part"

# A snapshot is a gzip archive that carries checksums of its members.
check="$(mktemp -d)"
trap 'rm -rf "$file.part" "$check"' EXIT
tar -xzf "$file.part" -C "$check"
(cd "$check" && sha256sum --quiet -c SHA256SUMS)
mv "$file.part" "$file"
echo "saved $file ($(stat -c %s "$file") bytes)"

# Names sort by date. Only this script's files are removed.
find "$dir" -maxdepth 1 -type f -name 'vault-????????-??????.snap' | sort -r | tail -n +$((keep + 1)) | xargs -r -d '\n' rm --
