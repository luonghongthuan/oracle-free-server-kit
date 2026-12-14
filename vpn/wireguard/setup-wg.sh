#!/bin/bash
# Plain WireGuard VPN without Tailscale: wg0 on UDP 51820, one client config per run.
# Also add an ingress rule for UDP 51820 in the VCN Security List.
#   sudo vpn/wireguard/setup-wg.sh <client-name>   -> /etc/wireguard/clients/<client-name>.conf + QR code
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NAME=${1:?client name}
PORT=51820 NET=10.66.66
IF=$(ip route show default | awk '{print $5; exit}')
PUB=${WG_ENDPOINT:-$(curl -fsS https://ifconfig.me)}
DEBIAN_FRONTEND=noninteractive apt-get install -yq wireguard qrencode >/dev/null
umask 077
mkdir -p /etc/wireguard/clients
cd /etc/wireguard
[ -f "clients/$NAME.conf" ] && { echo "client $NAME exists"; exit 1; }
[ -f server.key ] || { wg genkey > server.key; wg pubkey < server.key > server.pub; }
if [ ! -f wg0.conf ]; then
  cat > wg0.conf <<CONF
[Interface]
Address = $NET.1/24
ListenPort = $PORT
PrivateKey = $(cat server.key)
PostUp = iptables -I FORWARD 1 -i wg0 -j ACCEPT; iptables -I FORWARD 1 -o wg0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT; iptables -t nat -A POSTROUTING -s $NET.0/24 -o $IF -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT; iptables -D FORWARD -o wg0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT; iptables -t nat -D POSTROUTING -s $NET.0/24 -o $IF -j MASQUERADE
CONF
fi
n=$(( $(grep -c '^\[Peer\]' wg0.conf || true) + 2 ))
ck=$(wg genkey); cp=$(printf '%s' "$ck" | wg pubkey)
printf '\n[Peer]\n# %s\nPublicKey = %s\nAllowedIPs = %s.%s/32\n' "$NAME" "$cp" "$NET" "$n" >> wg0.conf
cat > "clients/$NAME.conf" <<CONF
[Interface]
PrivateKey = $ck
Address = $NET.$n/32
DNS = 1.1.1.1

[Peer]
PublicKey = $(cat server.pub)
Endpoint = $PUB:$PORT
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
CONF
printf 'net.ipv4.ip_forward = 1\n' > /etc/sysctl.d/99-wireguard.conf
sysctl -q -p /etc/sysctl.d/99-wireguard.conf
"$HERE/../../server/open-port.sh" udp "$PORT"
systemctl enable -q wg-quick@wg0
systemctl restart wg-quick@wg0
wg show wg0 | head -4
qrencode -t ansiutf8 < "clients/$NAME.conf"
echo "client config: /etc/wireguard/clients/$NAME.conf"
