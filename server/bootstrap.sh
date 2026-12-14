#!/bin/bash
# First-boot baseline for an Oracle Cloud Ubuntu 24.04 instance (A1, aarch64). Safe to run again.
#   sudo server/bootstrap.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive

apt-get update -q
apt-get upgrade -yq
apt-get install -yq fail2ban unattended-upgrades iptables-persistent age sqlite3 jq curl

install -m 644 "$HERE/files/60-hardening.conf" /etc/ssh/sshd_config.d/60-hardening.conf
install -d -m 755 /run/sshd
sshd -t
systemctl try-reload-or-restart ssh

install -m 644 "$HERE/files/60-net-perf.conf" /etc/sysctl.d/60-net-perf.conf
sysctl -q --system

install -m 644 "$HERE/files/jail.local" /etc/fail2ban/jail.local
systemctl enable -q fail2ban
systemctl restart fail2ban

install -m 644 "$HERE/files/52unattended-reboot" /etc/apt/apt.conf.d/52unattended-reboot
systemctl enable -q unattended-upgrades

command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh

echo "baseline done: $(sshd -T | grep -E '^(passwordauthentication|permitrootlogin) ' | tr '\n' ' ')"
echo "fail2ban: $(systemctl is-active fail2ban), congestion control: $(sysctl -n net.ipv4.tcp_congestion_control)"
echo "next: sudo tailscale up, test ssh over the tailnet, then remove port 22 from the Security List"
