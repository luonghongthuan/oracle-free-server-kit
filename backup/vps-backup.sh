#!/bin/bash
# Nightly backup package: consistent copies of SQLite databases + selected config, one tar.gz, mode 600.
# Edit SQLITE and PATHS for your services. Output: /var/backups/vps/vps-backup.tar.gz
set -euo pipefail
OUT=/var/backups/vps
OWNER=${BACKUP_OWNER:-ubuntu}
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT" "$STAGE/db"

SQLITE=(
  /home/ubuntu/services/notes/data/notes.db
)
PATHS=(
  home/ubuntu/services
  etc/caddy
  etc/ssh/sshd_config.d
  etc/systemd/system
  usr/local/bin
)

for db in "${SQLITE[@]}"; do
  [ -f "$db" ] || { echo "WARN missing $db" >&2; continue; }
  python3 - "$db" "$STAGE/db/$(echo "${db#/}" | tr / _).bak" <<'PY'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
dst.close()
src.close()
PY
done

existing=()
for p in "${PATHS[@]}"; do [ -e "/$p" ] && existing+=("$p"); done
tar --warning=no-file-changed -czf "$STAGE/vps-backup.tar.gz" \
  --exclude='*.db' --exclude='*.db-wal' --exclude='*.db-shm' --exclude='*.sqlite*' \
  -C / "${existing[@]}" -C "$STAGE" db || [ $? -eq 1 ]
install -m 600 -o "$OWNER" -g "$OWNER" "$STAGE/vps-backup.tar.gz" "$OUT/vps-backup.tar.gz"
echo "$(date '+%F %T') ok $(stat -c %s "$OUT/vps-backup.tar.gz") bytes"
