#!/usr/bin/env python3
"""Oracle Cloud cost watchdog. Runs on the VPS with instance principal auth (no API key on disk).

Alerts (Telegram and/or OCI Notifications email) when anything could start costing money:
cost above 0 this month, a non-free VM, A1 usage projected over the free pool, storage over 200 GB,
more than 5 volume backups, a guard quota or the budget removed, unknown resource types, disk >= 85%.

  python3 watchdog.py            # check, alert only when the list of issues changes
  python3 watchdog.py --summary  # always send a short report (weekly timer)
Config: ~/oci-watchdog/config.json (see config.example.json).
"""
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, "oci-watchdog")
CFG = json.load(open(os.path.join(BASE, "config.json")))
STATE = os.path.join(BASE, "state.json")
TENANCY = CFG["tenancy"]
EXPECTED_QUOTAS = {"always-free-only", "zero-paid-services", "billing-hardening"}
ALLOWED_TYPES = {
    "BootVolume", "Budget", "CustomerDnsZone", "DnsResolver", "DnsView", "Group", "InternetGateway",
    "OnsSubscription", "OnsTopic", "PrivateIp", "Quota", "RouteTable", "SecurityList", "Subnet",
    "TagDefault", "TagNamespace", "User", "Vcn", "Vnic", "Instance", "DhcpOptions", "Policy",
    "DynamicResourceGroup", "Compartment", "IdentityProvider", "Domain", "NetworkSecurityGroup",
    "Volume", "VolumeBackupPolicy", "BootVolumeBackup", "VolumeBackup",
}
FREE_BACKUPS = 5
A1_MAX_OCPU, A1_MAX_GB, MICRO_MAX = CFG.get("a1_max_ocpu", 4), CFG.get("a1_max_gb", 24), 2
A1_POOL_OCPU_H, A1_POOL_GB_H = CFG.get("a1_pool_ocpu_h", 1500), CFG.get("a1_pool_gb_h", 9000)
STORAGE_MAX_GB, VPU_MAX = 200, 10
DISK_WARN_PCT = 85


def oci(*args):
    env = dict(os.environ, OCI_CLI_AUTH="instance_principal", PYTHONWARNINGS="ignore",
               PATH=os.path.join(HOME, ".local", "bin") + ":" + os.environ.get("PATH", ""))
    out = subprocess.run(["oci", *args], capture_output=True, text=True, env=env, timeout=300)
    if out.returncode != 0:
        raise RuntimeError(f"oci {args[0]} {args[1]}: {out.stderr.strip()[-300:]}")
    return json.loads(out.stdout) if out.stdout.strip() else {}


def usage(query_type, group_by):
    today = dt.datetime.now(dt.timezone.utc).date()
    start = today.replace(day=1)
    data = oci("usage-api", "usage-summary", "request-summarized-usages", "--tenant-id", TENANCY,
               "--granularity", "DAILY", "--query-type", query_type,
               "--time-usage-started", f"{start}T00:00:00Z",
               "--time-usage-ended", f"{today + dt.timedelta(days=1)}T00:00:00Z",
               "--group-by", json.dumps([group_by]))
    return [i for i in data.get("data", {}).get("items", [])
            if (i.get("time-usage-started") or "")[:10] >= str(start)]


def checks():
    issues, facts = [], []

    items = usage("COST", "service")
    total = sum(float(i.get("computed-amount") or 0) for i in items)
    cur = next((i.get("currency") for i in items if i.get("currency")), "USD")
    facts.append(f"Cost this month: {total:.4f} {cur}")
    if total > 0:
        by_service = {}
        for i in items:
            by_service[i.get("service")] = by_service.get(i.get("service"), 0) + float(i.get("computed-amount") or 0)
        detail = ", ".join(f"{k} {v:.4f}" for k, v in sorted(by_service.items(), key=lambda x: -x[1]) if v > 0)
        issues.append(f"COST {total:.4f} {cur} this month: {detail}")

    instances = oci("compute", "instance", "list", "-c", TENANCY, "--all").get("data", [])
    a1_ocpu = a1_gb = micro = 0
    for i in instances:
        if i["lifecycle-state"] in ("TERMINATED", "TERMINATING"):
            continue
        shape, cfg = i["shape"], i.get("shape-config") or {}
        if shape == "VM.Standard.A1.Flex":
            a1_ocpu += cfg.get("ocpus") or 0
            a1_gb += cfg.get("memory-in-gbs") or 0
        elif shape == "VM.Standard.E2.1.Micro":
            micro += 1
        else:
            issues.append(f"VM outside Always Free: {i['display-name']} ({shape})")
    facts.append(f"A1: {a1_ocpu:g} OCPU / {a1_gb:g} GB, Micro: {micro}")
    if a1_ocpu > A1_MAX_OCPU or a1_gb > A1_MAX_GB or micro > MICRO_MAX:
        issues.append(f"Compute over the free shape: A1 {a1_ocpu:g}/{A1_MAX_OCPU} OCPU, "
                      f"{a1_gb:g}/{A1_MAX_GB} GB, Micro {micro}/{MICRO_MAX}")

    ocpu_h = gb_h = 0.0
    for i in usage("USAGE", "skuName"):
        sku = i.get("sku-name") or ""
        if "A1 - Memory" in sku:
            gb_h += float(i.get("computed-quantity") or 0)
        elif "A1" in sku:
            ocpu_h += float(i.get("computed-quantity") or 0)
    now = dt.datetime.now(dt.timezone.utc)
    nxt = (now.replace(day=28) + dt.timedelta(days=4)).replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    left_h = (nxt - now).total_seconds() / 3600
    proj_o, proj_g = ocpu_h + a1_ocpu * left_h, gb_h + a1_gb * left_h
    facts.append(f"A1 month to date: {ocpu_h:.0f}/{A1_POOL_OCPU_H} OCPU-h, {gb_h:.0f}/{A1_POOL_GB_H} GB-h; "
                 f"projected {proj_o:.0f} OCPU-h, {proj_g:.0f} GB-h")
    if proj_o > A1_POOL_OCPU_H or proj_g > A1_POOL_GB_H:
        issues.append(f"A1 projected over the free pool {A1_POOL_OCPU_H} OCPU-h / {A1_POOL_GB_H} GB-h")

    boots = oci("bv", "boot-volume", "list", "-c", TENANCY, "--availability-domain",
                CFG["availability_domain"], "--all").get("data", [])
    vols = oci("bv", "volume", "list", "-c", TENANCY, "--all").get("data", [])
    storage = 0
    for v in boots + vols:
        if v["lifecycle-state"] in ("TERMINATED", "TERMINATING"):
            continue
        storage += v.get("size-in-gbs") or 0
        if (v.get("vpus-per-gb") or 0) > VPU_MAX or v.get("is-auto-tune-enabled"):
            issues.append(f"Disk {v['display-name']} set to higher performance (VPU {v.get('vpus-per-gb')}): billed")
    facts.append(f"Block storage: {storage} / {STORAGE_MAX_GB} GB")
    if storage > STORAGE_MAX_GB:
        issues.append(f"Over 200 GB free storage: {storage} GB")
    backups = [x for x in oci("bv", "boot-volume-backup", "list", "-c", TENANCY, "--all").get("data", [])
               + oci("bv", "backup", "list", "-c", TENANCY, "--all").get("data", [])
               if x["lifecycle-state"] not in ("TERMINATED", "TERMINATING")]
    facts.append(f"Volume backups: {len(backups)} / {FREE_BACKUPS}")
    if len(backups) > FREE_BACKUPS:
        issues.append(f"Over {FREE_BACKUPS} free volume backups: {len(backups)}")

    quotas = {q["name"] for q in oci("limits", "quota", "list", "-c", TENANCY, "--all").get("data", [])
              if q.get("lifecycle-state") == "ACTIVE"}
    missing = EXPECTED_QUOTAS - quotas
    if missing:
        issues.append(f"Guard quota removed: {', '.join(sorted(missing))}")
    budgets = oci("budgets", "budget", "budget", "list", "-c", TENANCY, "--all").get("data", [])
    if not any(b.get("display-name") == "zero-spend-guard" for b in budgets):
        issues.append("Budget zero-spend-guard is gone")

    found = oci("search", "resource", "structured-search", "--query-text", "query all resources", "--limit", "1000")
    unknown = sorted({f"{r['resource-type']}:{r.get('display-name') or r['identifier'][-8:]}"
                      for r in found.get("data", {}).get("items", [])
                      if r["resource-type"] not in ALLOWED_TYPES
                      and r.get("lifecycle-state") not in ("TERMINATED", "DELETED")})
    if unknown:
        issues.append("Unknown resources (check whether they bill): " + ", ".join(unknown[:20]))

    for mnt in ("/", "/srv/data"):
        if os.path.ismount(mnt):
            u = shutil.disk_usage(mnt)
            pct = u.used * 100 // (u.used + u.free)
            facts.append(f"Disk {mnt}: {pct}%")
            if pct >= DISK_WARN_PCT:
                issues.append(f"Disk {mnt} at {pct}% (free, but a full disk breaks apps)")
    return issues, facts


def telegram(text):
    if not CFG.get("telegram_bot_token"):
        return
    try:
        data = urllib.parse.urlencode({"chat_id": CFG["telegram_chat_id"], "text": text}).encode()
        urllib.request.urlopen(f"https://api.telegram.org/bot{CFG['telegram_bot_token']}/sendMessage", data, timeout=20)
    except Exception as e:
        print("telegram failed:", type(e).__name__, file=sys.stderr)


def email(title, body):
    if not CFG.get("ons_topic"):
        return
    try:
        oci("ons", "message", "publish", "--topic-id", CFG["ons_topic"], "--title", title, "--body", body)
    except Exception as e:
        print("email failed:", str(e)[:200], file=sys.stderr)


def main():
    summary = "--summary" in sys.argv
    stamp = dt.datetime.now().strftime("%Y-%m-%d %H:%M")
    try:
        issues, facts = checks()
    except Exception as e:
        msg = f"[Oracle watchdog] {stamp} check failed: {str(e)[:300]}"
        print(msg)
        telegram(msg)
        email("Oracle Cloud watchdog failed", msg)
        sys.exit(1)

    prev = json.load(open(STATE)) if os.path.exists(STATE) else {}
    key = "|".join(issues)
    print(stamp, "issues:", issues or "none", "|", "; ".join(facts))
    if issues and (key != prev.get("key") or summary):
        body = "\n".join(["Oracle Cloud: something may start costing money", *[f"- {i}" for i in issues], "", *facts])
        telegram(body)
        email("Oracle Cloud cost alert", body)
    elif not issues and prev.get("key"):
        telegram("Oracle Cloud: all clear again.\n" + "\n".join(facts))
    elif summary:
        telegram("Oracle Cloud this week: 0 cost.\n" + "\n".join(facts))
    json.dump({"key": key, "at": stamp, "ok": not issues, "issues": issues, "facts": facts}, open(STATE, "w"))


if __name__ == "__main__":
    main()
