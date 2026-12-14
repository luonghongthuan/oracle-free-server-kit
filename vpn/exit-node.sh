#!/bin/bash
# Make this VPS a Tailscale exit node (steps from tailscale.com/docs, Linux). Approve it once in the
# admin console: Machines > the VPS > Edit route settings > Use as exit node.
#   sudo vpn/exit-node.sh
set -euo pipefail
printf 'net.ipv4.ip_forward = 1\nnet.ipv6.conf.all.forwarding = 1\n' > /etc/sysctl.d/99-tailscale.conf
sysctl -p /etc/sysctl.d/99-tailscale.conf
tailscale set --advertise-exit-node
tailscale debug prefs | grep -A3 AdvertiseRoutes
