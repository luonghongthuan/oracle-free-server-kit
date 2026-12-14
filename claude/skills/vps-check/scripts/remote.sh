# shellcheck shell=bash
# Runs on a VPS as ubuntu (sudo). Read-only. Prints LEVEL<TAB>check<TAB>detail.
r() { printf '%s\t%s\t%s\n' "$1" "$2" "$3"; }
lvl() { if [ "$1" -ge "$3" ]; then echo CRIT; elif [ "$1" -ge "$2" ]; then echo WARN; else echo OK; fi; }
age_h() { echo $(( ( $(date +%s) - $(sudo stat -c %Y "$1") ) / 3600 )); }

r INFO uptime "$(uptime -p), load $(cut -d' ' -f1-3 /proc/loadavg), $(nproc) cpu"
m=$(free -m | awk '/^Mem/{printf "%d", ($2-$7)*100/$2}'); r "$(lvl "$m" 85 95)" memory "$(free -h | awk '/^Mem/{print $3"/"$2}') (${m}% not available)"
for p in / /srv/data; do
  mountpoint -q $p || continue
  u=$(df --output=pcent $p | tail -1 | tr -dc 0-9); r "$(lvl "$u" 80 90)" "disk $p" "$(df -h --output=used,size $p | tail -1 | awk '{print $1"/"$2}') (${u}%)"
done
f=$(systemctl --failed --no-legend --plain | awk '{print $1}' | tr '\n' ' '); [ -z "$f" ] && r OK units "no failed units" || r CRIT units "failed: $f"

if systemctl cat oci-watchdog >/dev/null 2>&1; then
  w=$(sudo journalctl -u oci-watchdog --since -7h --no-pager -o cat | grep 'issues:' | tail -1)
  case "$w" in
    '') r CRIT watchdog "no run in the last 7h" ;;
    *'issues: none'*) r OK watchdog "${w:0:160}" ;;
    *) r CRIT watchdog "$w" ;;
  esac
fi

b=/var/backups/vps/vps-backup.tar.gz
if systemctl cat vps-backup >/dev/null 2>&1; then
  lr=$(sudo journalctl -u vps-backup --since -8d --no-pager -o short-iso 2>/dev/null | grep -E ' ok [0-9]+ bytes|Failed with result' | tail -1)
  if ! sudo test -f $b; then r CRIT vps-backup "missing $b"
  elif [[ $lr == *'Failed with result'* ]]; then r CRIT vps-backup "last run failed at ${lr:0:16}; file is $(age_h $b)h old"
  else h=$(age_h $b); [ "$h" -le 30 ] && r OK vps-backup "${h}h old, $(sudo du -h $b | cut -f1)" || r CRIT vps-backup "stale: ${h}h old"; fi
fi
if sudo test -f /var/log/xbackup-push.log; then
  x=$(sudo tail -1 /var/log/xbackup-push.log)
  case "$x" in
    *" end ok "*)
      t=$(( ( $(date +%s) - $(date -d "${x:0:19}" +%s) ) / 3600 ))
      [ "$t" -le 30 ] && r OK xbackup-push "${x:0:120}" || r CRIT xbackup-push "last ok ${t}h ago" ;;
    *) r CRIT xbackup-push "last line: $x" ;;
  esac
fi
for d in /srv/xbackup/files /srv/data/xbackup/files; do
  sudo test -d $d || continue
  n=$(sudo ls -t $d | head -1); [ -z "$n" ] && { r CRIT xbackup-recv "empty $d"; continue; }
  [[ $n =~ ^[A-Za-z0-9._-]{1,80}$ ]] || { r CRIT xbackup-recv "unexpected file name in $d"; continue; }
  h=$(age_h "$d/$n"); [ "$h" -le 30 ] && r OK xbackup-recv "$n, ${h}h old" || r CRIT xbackup-recv "stale: $n, ${h}h old"
done

if command -v docker >/dev/null; then
  bad=$(sudo docker ps -a --format '{{.Names}}:{{.Status}}' | grep -E 'unhealthy|Restarting|Dead' | tr '\n' ' ')
  [ -z "$bad" ] && r OK docker "$(sudo docker ps -q | wc -l) running" || r CRIT docker "$bad"
fi
if command -v incus >/dev/null; then
  bad=$(sudo incus list -c ns --format csv | grep -v ',RUNNING' | tr '\n' ' ')
  [ -z "$bad" ] && r OK incus "$(sudo incus list -c n --format csv | wc -l) running" || r WARN incus "not running: $bad"
fi

s=$(sudo sshd -T 2>/dev/null | grep -E '^(permitrootlogin|passwordauthentication) ' | sort | tr '\n' ' ')
[ "$s" = "passwordauthentication no permitrootlogin no " ] && r OK sshd "$s" || r WARN sshd "$s"
if systemctl is-active -q fail2ban; then
  n=$(sudo fail2ban-client status sshd 2>/dev/null | awk -F: '/Currently banned/{gsub(/[ \t]/,"",$2); print $2}')
  [ -n "$n" ] && r OK fail2ban "active, $n banned now" || r WARN fail2ban "active, but the sshd jail could not be read"
else r WARN fail2ban "not active"; fi
if tailscale status --peers=false >/dev/null 2>&1; then r OK tailscale "up, $(tailscale ip -4)"; else r CRIT tailscale "down"; fi
p=$(apt list --upgradable 2>/dev/null | grep -c upgradable); r INFO updates "$p pending"
[ -f /var/run/reboot-required ] && r WARN reboot "required" || r OK reboot "not required"
