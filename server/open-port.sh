#!/bin/bash
# Open a port in the host firewall of the Oracle Ubuntu image. The image ships iptables rules that end in
# "-A INPUT -j REJECT", so a rule appended after it (what ufw or a plain -A does) never matches.
# This inserts the rule above the REJECT line and saves it so it survives a reboot.
#   sudo server/open-port.sh tcp 443 [source-cidr]
set -euo pipefail
proto=$1 port=$2 src=${3:-0.0.0.0/0}
rule=(-p "$proto" -s "$src" --dport "$port" -m conntrack --ctstate NEW -j ACCEPT)
if iptables -C INPUT "${rule[@]}" 2>/dev/null; then echo "already open: $proto $port from $src"; exit 0; fi
line=$(iptables -L INPUT --line-numbers -n | awk '$2=="REJECT"{print $1; exit}')
if [ -n "$line" ]; then iptables -I INPUT "$line" "${rule[@]}"; else iptables -A INPUT "${rule[@]}"; fi
netfilter-persistent save >/dev/null 2>&1
echo "opened: $proto $port from $src (remember the matching Security List rule)"
