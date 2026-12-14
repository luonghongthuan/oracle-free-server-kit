#!/bin/bash
# SOCKS5 proxy bound to this VPS's Tailscale IP only: reachable from your own devices, invisible to the internet.
# The unit blocks loopback and 169.254.0.0/16, so the proxy cannot reach local admin ports or the instance metadata;
# 127.0.0.53 (systemd-resolved) stays allowed, otherwise the proxy cannot resolve host names.
#   sudo vpn/install-socks.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
DEBIAN_FRONTEND=noninteractive apt-get install -yq microsocks >/dev/null
ip=$(tailscale ip -4)
sed "s/TAILNET_IP/$ip/" "$HERE/socks-tailnet.service" > /etc/systemd/system/socks-tailnet.service
systemctl daemon-reload
systemctl enable --now socks-tailnet
ss -ltn "sport = :1080"
