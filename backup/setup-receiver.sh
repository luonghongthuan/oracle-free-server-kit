#!/bin/bash
# Run on the VPS that RECEIVES backups. Creates an sftp-only user "xbackup", chrooted to /srv/xbackup,
# that can only add new files to /files: files land read-only and remove, rename and chmod are refused,
# so a stolen push key cannot delete or overwrite older copies. Copies older than 8 days are deleted by cron.
#   sudo backup/setup-receiver.sh "ssh-ed25519 AAAA... root@sender"
set -euo pipefail
KEY=${1:?public key of the sender}
id xbackup >/dev/null 2>&1 || useradd --system --home-dir /srv/xbackup --shell /usr/sbin/nologin xbackup
install -d -o root -g root -m 755 /srv/xbackup /etc/ssh/authorized_keys
install -d -o xbackup -g xbackup -m 755 /srv/xbackup/files
printf '%s\n' "$KEY" > /etc/ssh/authorized_keys/xbackup
chmod 644 /etc/ssh/authorized_keys/xbackup
if ! grep -q '^Match User xbackup' /etc/ssh/sshd_config; then
  cat >> /etc/ssh/sshd_config <<'CONF'

Match User xbackup
    AuthorizedKeysFile /etc/ssh/authorized_keys/xbackup
    ChrootDirectory /srv/xbackup
    ForceCommand internal-sftp -d /files -u 0222 -P remove,rename,posix-rename,setstat,fsetstat
    AllowTcpForwarding no
    X11Forwarding no
    PermitTTY no
    PasswordAuthentication no
CONF
fi
install -d -m 755 /run/sshd
sshd -t
systemctl try-reload-or-restart ssh
printf '#!/bin/sh\nfind /srv/xbackup/files -type f -name "*.age" -mtime +8 -delete\n' > /etc/cron.daily/xbackup-retention
chmod 755 /etc/cron.daily/xbackup-retention
echo "receiver ready: sftp xbackup@$(tailscale ip -4 2>/dev/null || hostname -I | cut -d' ' -f1)"
