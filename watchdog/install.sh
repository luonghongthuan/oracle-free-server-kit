#!/bin/bash
# Install the cost watchdog on the VPS as the ubuntu user (needs the dynamic group + policy from
# oci/watchdog-policy.txt first). Edit ~/oci-watchdog/config.json afterwards, then run it once by hand.
#   bash watchdog/install.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
command -v uv >/dev/null || curl -LsSf https://astral.sh/uv/install.sh | sh
"$HOME/.local/bin/uv" tool install oci-cli
mkdir -p ~/oci-watchdog
install -m 755 "$HERE/watchdog.py" ~/oci-watchdog/watchdog.py
[ -f ~/oci-watchdog/config.json ] || install -m 600 "$HERE/config.example.json" ~/oci-watchdog/config.json
for u in oci-watchdog.service oci-watchdog.timer oci-watchdog-summary.service oci-watchdog-summary.timer; do
  sudo install -m 644 "$HERE/$u" /etc/systemd/system/$u
done
sudo systemctl daemon-reload
sudo systemctl enable --now oci-watchdog.timer oci-watchdog-summary.timer
echo "now edit ~/oci-watchdog/config.json, then: python3 ~/oci-watchdog/watchdog.py"
