#!/bin/bash
# Put the cost guards on a tenancy: three quota policies and a monthly budget of 1 (billing currency) with two alerts.
# Run from your laptop with an admin OCI CLI profile. DRY_RUN=1 only prints what it would create.
#   oci/apply-guards.sh <profile> <alert-email>
set -euo pipefail
P=$1 EMAIL=$2
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(awk -v p="[$P]" '{sub(/\r$/,"")} /^\[/{f=($0==p)} f&&/^tenancy/{sub(/^[^=]*= */,""); print; exit}' "$HOME/.oci/config")
[ -n "$T" ] || { echo "no tenancy for profile $P in ~/.oci/config" >&2; exit 1; }
o() { oci --profile "$P" "$@" | tr -d '\r'; }
run() { if [ "${DRY_RUN:-0}" = 1 ]; then echo "would: $*"; else "$@"; fi; }

for q in always-free-only billing-hardening zero-paid-services; do
  id=$(o limits quota list -c "$T" --all --query "data[?name=='$q'].id | [0]" --raw-output)
  if [[ $id == ocid1.* ]]; then echo "quota $q: exists"; continue; fi
  run oci --profile "$P" limits quota create -c "$T" --name "$q" --description "cost guard: $q" \
    --statements "$(tr -d '\r' < "$HERE/quotas/$q.txt" | jq -R . | jq -sc .)" --query data.name --raw-output
done

id=$(o budgets budget budget list -c "$T" --query "data[?\"display-name\"=='zero-spend-guard'].id | [0]" --raw-output)
if [[ $id == ocid1.* ]]; then echo "budget zero-spend-guard: exists"; exit 0; fi
if [ "${DRY_RUN:-0}" = 1 ]; then echo "would: create budget zero-spend-guard (amount 1 in the billing currency, ACTUAL + FORECAST alerts to $EMAIL)"; exit 0; fi
B=$(o budgets budget budget create -c "$T" --amount 1 --reset-period MONTHLY --target-type COMPARTMENT \
  --targets "[\"$T\"]" --display-name zero-spend-guard --query data.id --raw-output)
for t in ACTUAL FORECAST; do
  o budgets budget alert-rule create --budget-id "$B" --type "$t" --threshold 1 --threshold-type PERCENTAGE \
    --recipients "$EMAIL" --display-name "zero-spend-$t" --query data.id --raw-output >/dev/null
done
echo "budget zero-spend-guard: created with ACTUAL and FORECAST alerts"
