#!/bin/bash
# Read-only health and cost check of the VPS boxes. Exit: 0 ok, 1 warn, 2 critical.
#   check.sh [--no-cost]
DIR=$(cd "$(dirname "$0")" && pwd)
HOSTS=${VPS_HOSTS:-"vps-a vps-b"}
PROFILES=${OCI_PROFILES:-"DEFAULT"}
URLS=${VPS_URLS:-}
PUBLIC=${VPS_PUBLIC_IPS:-}
OUT=$(mktemp); trap 'rm -f "$OUT"' EXIT
r() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$OUT"; }

for h in $HOSTS; do
  echo "== $h"
  res=$(tr -d '\r' < "$DIR/remote.sh" | ssh -o BatchMode=yes -o ConnectTimeout=15 "$h" 'bash -s' 2>/dev/null | LC_ALL=C tr -d '\000-\010\013-\037\177')
  if [ -z "$res" ]; then r CRIT ssh "$h unreachable"; else printf '%s\n' "$res" | tee -a "$OUT"; fi
done

echo "== edge"
for u in $URLS; do
  c=$(curl -sL -o /dev/null -m 20 -w '%{http_code}' "$u"); [ "$c" = 200 ] && r OK http "$c $u" || r CRIT http "$c $u"
done
for ip in $PUBLIC; do
  if timeout 6 bash -c "exec 3<>/dev/tcp/$ip/22" 2>/dev/null; then r CRIT public-ssh "port 22 open on $ip"; else r OK public-ssh "port 22 closed on $ip"; fi
done

if [ "$1" != --no-cost ]; then
  if ! command -v oci >/dev/null || [ ! -f "$HOME/.oci/config" ]; then
    echo "== cost"; r INFO cost "oci CLI not configured here; rely on the watchdog lines above"
  else
    y=$(date -u +%Y); mo=$(date -u +%m); ny=$y; nm=$(( 10#$mo + 1 )); [ $nm -gt 12 ] && { nm=1; ny=$((y+1)); }
    from=$y-$mo-01T00:00:00Z; to=$(printf '%04d-%02d-01T00:00:00Z' $ny $nm)
    for P in $PROFILES; do
      echo "== cost $P"
      T=$(awk -v p="[$P]" '{sub(/\r$/,"")} /^\[/{f=($0==p)} f&&/^tenancy/{sub(/^[^=]*= */,""); print; exit}' "$HOME/.oci/config")
      o() { oci --profile "$P" "$@" 2>/dev/null | tr -d '\r'; }
      u() { o usage-api usage-summary request-summarized-usages --tenant-id "$T" --granularity DAILY --time-usage-started "$from" --time-usage-ended "$to" "$@"; }
      c=$(u --query-type COST --query "sum(data.items[?starts_with(\"time-usage-started\", '$y-$mo')].\"computed-amount\")" --raw-output)
      if [[ ! $c =~ ^[0-9.eE+-]+$ ]]; then r WARN cost "could not read usage-api ($P)"
      elif awk "BEGIN{exit !($c>0)}"; then r CRIT cost "$c this month; list SKUs before anything else"
      else r OK cost "0 this month"; fi
      a1=$(u --query-type USAGE --group-by '["skuPartNumber","unit"]' --query "sum(data.items[?\"sku-part-number\"=='B93297' && starts_with(\"time-usage-started\", '$y-$mo')].\"computed-quantity\")" --raw-output)
      gb=$(u --query-type USAGE --group-by '["skuPartNumber","unit"]' --query "sum(data.items[?\"sku-part-number\"=='B93298' && starts_with(\"time-usage-started\", '$y-$mo')].\"computed-quantity\")" --raw-output)
      r INFO a1 "${a1:-?} OCPU-h, ${gb:-?} GB-h month to date"
      n=$(o compute instance list -c "$T" --all --query 'length(data[?"lifecycle-state"!=`TERMINATED`])' --raw-output)
      if [ -z "$n" ]; then r WARN instances "could not list instances ($P)"; elif [ "$n" = 1 ]; then r OK instances "1 instance"; else r CRIT instances "expected 1, found $n"; fi
    done
  fi
fi

c=$(grep -c '^CRIT' "$OUT"); w=$(grep -c '^WARN' "$OUT"); ok=$(grep -c '^OK' "$OUT")
echo "== summary: $c critical, $w warning, $ok ok"
[ "$c" -gt 0 ] && exit 2; [ "$w" -gt 0 ] && exit 1; exit 0
