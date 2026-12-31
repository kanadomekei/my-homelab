#!/usr/bin/env bash
# Copy the newest etcd, Vault and Open WebUI backups to R2, encrypted with the
# same password as the Velero file backups.
# usage: offsite-backup.sh [push]           upload what is not there yet
#        offsite-backup.sh list             show the copies
#        offsite-backup.sh get KEY FILE     download and decrypt one copy
set -euo pipefail
cd "$(dirname "$0")/../.."
source_dir="${BACKUP_DIR:-$HOME/backups}"
secrets=.local/recovery-secrets
password="$secrets/velero-repo-password.txt"
prefix=pc-backups
umask 077
[[ -s "$password" ]] || { echo "no encryption password" >&2 && exit 1; }
bucket_url="$(jq -er '.endpoint + "/" + .bucket' "$secrets/r2-location.json")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# The credentials go through stdin, so they are in no process list.
s3() {
	awk -F ' *= *' '/^aws_access_key_id/ {id = $2} /^aws_secret_access_key/ {key = $2}
		END {printf "user = \"%s:%s\"\n", id, key}' "$secrets/r2-credentials.ini" |
		curl -fsS --retry 3 --connect-timeout 10 --max-time 600 --config - --aws-sigv4 aws:amz:auto:s3 "$@"
}
crypt() { gpg --batch --quiet --no-symkey-cache --pinentry-mode loopback --passphrase-file "$password" "$@"; }

# Prints "date key size". A listing holds up to 1000 objects, far above 90 days of three.
list() {
	s3 "$bucket_url?list-type=2&prefix=$prefix/" | python3 -c '
import sys, xml.etree.ElementTree as tree
root = tree.fromstring(sys.stdin.buffer.read())
ns = {"s": root.tag[1:].partition("}")[0]}
for item in root.findall("s:Contents", ns):
    print(*(item.findtext("s:" + field, "", ns) for field in ("LastModified", "Key", "Size")))'
}

push() {
	local name file key status=0
	list >"$work/before"
	for name in etcd vault open-webui; do
		file="$(find "$source_dir/$name" -maxdepth 1 -type f -name "$name-*" ! -name '*.part' ! -name '*.raw' | sort | tail -1)"
		if [[ -z "$file" ]]; then
			echo "no $name backup to copy" >&2
			status=1
			continue
		fi
		key="$prefix/$name/${file##*/}.gpg"
		if awk '{print $2}' "$work/before" | grep -qxF "$key"; then
			echo "already there: $key"
			continue
		fi
		crypt --symmetric --cipher-algo AES256 -o "$work/upload" "$file"
		s3 -o /dev/null -T "$work/upload" "$bucket_url/$key"
		# Read it back, so a bad upload or a wrong password shows up today.
		s3 -o "$work/download" "$bucket_url/$key"
		crypt --decrypt "$work/download" | cmp - "$file"
		echo "copied $key ($(stat -c %s "$work/upload") bytes)"
		rm -f "$work/upload" "$work/download"
	done
	return "$status"
}

case "${1:-push}" in
push) push ;;
list) list ;;
get)
	[[ $# -eq 3 && ! -e "$3" ]] || { echo "usage: $0 get KEY NEW_FILE" >&2 && exit 2; }
	s3 -o "$work/download" "$bucket_url/$2"
	crypt --decrypt -o "$3" "$work/download"
	;;
*) sed -n '2,6s/^# //p' "$0" >&2 && exit 2 ;;
esac
