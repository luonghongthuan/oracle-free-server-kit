#!/bin/bash
# Caddy from its official apt repo, allowed to fetch Tailscale certificates for the *.ts.net name.
#   sudo web/install-caddy.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get install -yq debian-keyring debian-archive-keyring apt-transport-https curl gnupg >/dev/null
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
apt-get update -q && apt-get install -yq caddy
grep -q '^TS_PERMIT_CERT_UID=caddy' /etc/default/tailscaled 2>/dev/null || echo 'TS_PERMIT_CERT_UID=caddy' >> /etc/default/tailscaled
systemctl restart tailscaled
caddy version
