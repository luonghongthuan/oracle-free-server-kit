#!/bin/bash
# Run at HOME (a Linux box or NAS): pull the newest encrypted backup from each VPS, keep 30 days,
# and optionally copy to cloud storage with rclone. Copies stay encrypted; only you hold the age key.
#   backup/pull-offsite.sh vps-a vps-b     (SSH aliases that can read /srv/xbackup/files)
set -euo pipefail
DEST=${DEST:-$HOME/vps-backups}
for h in "$@"; do
  mkdir -p "$DEST/$h"
  f=$(ssh "$h" 'ls -1t /srv/xbackup/files/*.age | head -1')
  [[ $f =~ ^/srv/xbackup/files/[A-Za-z0-9._-]{1,80}\.age$ ]] || { echo "$h: unexpected file name, skipped" >&2; continue; }
  scp -q "$h:$f" "$DEST/$h/"
  echo "$h: $(basename "$f")"
done
find "$DEST" -type f -name '*.age' -mtime +30 -delete
if [ -n "${RCLONE_REMOTE:-}" ]; then rclone copy "$DEST" "$RCLONE_REMOTE" --max-age 48h; fi
