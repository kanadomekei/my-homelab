#!/usr/bin/env bash
# Put a backup made by backup.sh back: ./restore.sh FILE
# The current data moves to before-restore-<time>/ in the volume.
# RESTORE_VOLUME=<name> restores into another volume, for a drill.
set -euo pipefail
file="$(realpath "${1:?usage: restore.sh FILE}")"
cd "$(dirname "$0")"
volume="${RESTORE_VOLUME:-open-webui-data}"
image="$(sed -n 's/^Image=//p' quadlet/open-webui.container)"
tar -tzf "$file" | grep -x webui.db >/dev/null
[[ $volume != open-webui-data ]] || systemctl --user stop open-webui
./podman run --rm -i --network none -v "$volume:/data" --entrypoint sh "$image" -euc '
  cd /data
  old="before-restore-$(date +%Y%m%d-%H%M%S)"
  mkdir "$old"
  for path in webui.db webui.db-wal webui.db-shm uploads vector_db; do
    [ ! -e "$path" ] || mv "$path" "$old/"
  done
  mkdir -p uploads vector_db
  tar -xzf -
' < "$file"
[[ $volume != open-webui-data ]] || systemctl --user start open-webui
echo "restored $file into $volume"
