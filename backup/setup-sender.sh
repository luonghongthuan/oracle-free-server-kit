#!/bin/bash
# Run on the VPS that SENDS backups. Installs the backup + push scripts and timers, creates the push key.
#   sudo backup/setup-sender.sh <peer-tailnet-ip> <age-recipient>
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PEER=${1:?peer ip} RCPT=${2:?age recipient}
DEBIAN_FRONTEND=noninteractive apt-get install -yq age >/dev/null
install -m 755 "$HERE/vps-backup.sh" /usr/local/bin/vps-backup.sh
install -m 755 "$HERE/xbackup-push" /usr/local/bin/xbackup-push
printf 'PEER=%s\nAGE_RECIPIENT=%s\n' "$PEER" "$RCPT" > /etc/default/xbackup
[ -f /root/.ssh/xbackup_ed25519 ] || ssh-keygen -q -t ed25519 -N '' -C "xbackup@$(hostname)" -f /root/.ssh/xbackup_ed25519
ssh-keyscan -t ed25519 "$PEER" 2>/dev/null >> /root/.ssh/known_hosts
for u in vps-backup.service vps-backup.timer xbackup-push.service xbackup-push.timer; do
  install -m 644 "$HERE/$u" /etc/systemd/system/$u
done
systemctl daemon-reload
systemctl enable -q --now vps-backup.timer xbackup-push.timer
echo "give this key to setup-receiver.sh on the peer:"
cat /root/.ssh/xbackup_ed25519.pub
