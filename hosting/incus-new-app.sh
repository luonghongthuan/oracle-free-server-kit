#!/bin/bash
# One Incus system container per app: its own filesystem, processes and limits; Docker can run inside.
# With a host port, the container's port 80 is published on the host loopback for Caddy to proxy.
#   sudo hosting/incus-new-app.sh <name> [cpu] [memory] [host-port]
set -euo pipefail
name=${1:?name} cpu=${2:-2} mem=${3:-4GiB} port=${4:-}
incus launch images:ubuntu/24.04 "$name" -c limits.cpu="$cpu" -c limits.memory="$mem" -c security.nesting=true
for _ in $(seq 30); do incus exec "$name" -- systemctl is-system-running 2>/dev/null | grep -qE 'running|degraded' && break; sleep 2; done
[ -n "$port" ] && incus config device add "$name" web proxy listen="tcp:127.0.0.1:$port" connect=tcp:127.0.0.1:80
incus list "$name" -c ns4
