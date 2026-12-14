#!/bin/bash
# SOCKS5 proxy bound to this VPS's Tailscale IP only: reachable from your own devices, invisible to the internet.
#   sudo vpn/install-socks.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
DEBIAN_FRONTEND=noninteractive apt-get install -yq microsocks >/dev/null
ip=$(tailscale ip -4)
sed "s/TAILNET_IP/$ip/" "$HERE/socks-tailnet.service" > /etc/systemd/system/socks-tailnet.service
systemctl daemon-reload
systemctl enable --now socks-tailnet
ss -ltn "sport = :1080"
