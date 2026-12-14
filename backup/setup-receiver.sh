#!/bin/bash
# Run on the VPS that RECEIVES backups. Creates an sftp-only user "xbackup", chrooted to /srv/xbackup,
# that can only add new files to /files: sftp requests are an allow-list (no remove, rename, chmod, links),
# files land read-only, so a stolen push key cannot delete or overwrite older copies. Copies older than 8 days
# are deleted by cron. Safe to run again: the Match block is rewritten each time.
#   sudo backup/setup-receiver.sh "ssh-ed25519 AAAA... root@sender"
set -euo pipefail
KEY=${1:?public key of the sender}
id xbackup >/dev/null 2>&1 || useradd --system --home-dir /srv/xbackup --shell /usr/sbin/nologin xbackup
install -d -o root -g root -m 755 /srv/xbackup /etc/ssh/authorized_keys
install -d -o xbackup -g xbackup -m 755 /srv/xbackup/files
printf '%s\n' "$KEY" > /etc/ssh/authorized_keys/xbackup
chmod 644 /etc/ssh/authorized_keys/xbackup
awk '/^Match User xbackup$/{skip=1; next} skip && /^(Match|Include) /{skip=0} !skip' /etc/ssh/sshd_config > /etc/ssh/sshd_config.new
cat >> /etc/ssh/sshd_config.new <<'CONF'
Match User xbackup
    AuthorizedKeysFile /etc/ssh/authorized_keys/xbackup
    ChrootDirectory /srv/xbackup
    ForceCommand internal-sftp -d /files -u 0222 -p open,close,write,lstat,fstat,stat,realpath,opendir,readdir,limits,expand-path
    AllowTcpForwarding no
    X11Forwarding no
    PermitTTY no
    PasswordAuthentication no
CONF
install -d -m 755 /run/sshd
sshd -t -f /etc/ssh/sshd_config.new
mv /etc/ssh/sshd_config.new /etc/ssh/sshd_config
systemctl try-reload-or-restart ssh
sshd -T -C user=xbackup,host=localhost,addr=127.0.0.1 | grep -i '^forcecommand'
printf '#!/bin/sh\nfind /srv/xbackup/files -type f -name "*.age" -mtime +8 -delete\n' > /etc/cron.daily/xbackup-retention
chmod 755 /etc/cron.daily/xbackup-retention
echo "receiver ready: sftp xbackup@$(tailscale ip -4 2>/dev/null || hostname -I | cut -d' ' -f1)"
