#!/bin/bash
# Allow HTTPS only from Cloudflare's edge, so nobody can reach the origin around the proxy.
#   sudo server/cloudflare-only-443.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
for cidr in $(curl -fsS https://www.cloudflare.com/ips-v4); do
  "$HERE/open-port.sh" tcp 443 "$cidr"
done
