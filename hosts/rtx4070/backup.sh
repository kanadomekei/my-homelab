#!/usr/bin/env bash
# Save the Open WebUI data (chats, users, uploads, RAG index) while it runs.
# The model cache is left out: Open WebUI downloads it again.
set -euo pipefail
cd "$(dirname "$0")"
dir="${BACKUP_DIR:-$HOME/backups/open-webui}"
keep=30
umask 077
mkdir -p "$dir"
file="$dir/open-webui-$(date +%Y%m%d-%H%M%S).tar.gz"
trap 'rm -f "$file.part"' EXIT

# SQLite files are copied with the backup API, so a write in progress is safe.
./podman exec -i open-webui python3 - > "$file.part" <<'PY'
import os, sqlite3, sys, tarfile, tempfile

os.chdir("/app/backend/data")
with tempfile.TemporaryDirectory() as tmp, tarfile.open(
    fileobj=sys.stdout.buffer, mode="w|gz"
) as tar:
    paths = ["webui.db"]
    for top in ("uploads", "vector_db"):
        for root, dirs, files in os.walk(top):
            paths += [os.path.join(root, name) for name in dirs + files]
    for path in paths:
        if path.endswith(("-wal", "-shm", "-journal")):
            continue
        if path.endswith((".db", ".sqlite3")):
            copy = os.path.join(tmp, "copy.db")
            source, target = sqlite3.connect(path), sqlite3.connect(copy)
            source.backup(target)
            result = target.execute("pragma integrity_check").fetchone()[0]
            source.close()
            target.close()
            if result != "ok":
                sys.exit(f"{path}: {result}")
            tar.add(copy, path)
            os.remove(copy)
        else:
            tar.add(path, path, recursive=False)
PY

# Listing reads the whole archive, so a truncated file fails here.
tar -tzf "$file.part" | grep -x webui.db >/dev/null
mv "$file.part" "$file"
echo "saved $file ($(stat -c %s "$file") bytes)"

# Names sort by date. Only this script's files are removed.
find "$dir" -maxdepth 1 -type f -name 'open-webui-????????-??????.tar.gz' | sort -r | tail -n +$((keep + 1)) | xargs -r -d '\n' rm --
