# oracle-free-server-kit

Scripts and config to run a free Oracle Cloud (Always Free / A1 Ampere) Ubuntu server the way a small team would:
locked down, cost-guarded, reachable only over Tailscale, operated with Claude Code, and used as a VPN,
web server, app host and backup target.

Companion repo for the 4-part series on luonghongthuan.com:

| Part | English | Tiếng Việt |
|---|---|---|
| 1. Create the server and connect | [EN](https://luonghongthuan.com/en/blog/oracle-free-server-01-create-connect/) | [VI](https://luonghongthuan.com/vi/blog/oracle-free-server-01-create-connect/) |
| 2. Security and cost guards | [EN](https://luonghongthuan.com/en/blog/oracle-free-server-02-security-cost-guard/) | [VI](https://luonghongthuan.com/vi/blog/oracle-free-server-02-security-cost-guard/) |
| 3. Operating it with Claude Code | [EN](https://luonghongthuan.com/en/blog/oracle-free-server-03-claude-code-ops/) | [VI](https://luonghongthuan.com/vi/blog/oracle-free-server-03-claude-code-ops/) |
| 4. VPN, web, hosting, backup | [EN](https://luonghongthuan.com/en/blog/oracle-free-server-04-vpn-web-hosting-backup/) | [VI](https://luonghongthuan.com/vi/blog/oracle-free-server-04-vpn-web-hosting-backup/) |

Video walkthrough of the whole series: [English (17 min)](https://youtu.be/YtGepjTD_r4) · [Tiếng Việt (18 phút)](https://youtu.be/7VtDI550kP4)

## Layout

| Path | What it does | Run where |
|---|---|---|
| `oci/apply-guards.sh` | Quota policies (`oci/quotas/*.txt`) + a monthly budget of 1 in the billing currency with ACTUAL and FORECAST alerts. `DRY_RUN=1` prints only. | Laptop, admin OCI CLI profile |
| `oci/watchdog-policy.txt` | Dynamic group + read-only policy for the watchdog | OCI console |
| `server/bootstrap.sh` | Updates, SSH hardening, BBR, fail2ban, auto updates with a 06:00 reboot, Tailscale | VPS, `sudo` |
| `server/open-port.sh` | Opens a port above the image's final `REJECT` rule and saves it | VPS, `sudo` |
| `server/cloudflare-only-443.sh` | HTTPS only from Cloudflare's edge | VPS, `sudo` |
| `watchdog/` | Cost watchdog every 6 h + weekly summary (Telegram and/or email) | VPS, user `ubuntu` |
| `claude/` | CLAUDE.md rules, permission deny/ask rules, the `vps-check` skill | Laptop, `~/.claude` |
| `vpn/exit-node.sh` | Tailscale exit node | VPS, `sudo` |
| `vpn/install-socks.sh` | SOCKS5 proxy bound to the tailnet IP only | VPS, `sudo` |
| `vpn/wireguard/setup-wg.sh` | Plain WireGuard server + one client config (QR code) per run | VPS, `sudo` |
| `web/` | Caddy install, Caddyfile example, Cloudflare Tunnel unit, a sample compose site | VPS |
| `hosting/` | One Incus container per app, Docker BuildKit cache cap, daily prune | VPS |
| `backup/` | Nightly package, age encryption, push to the other VPS (sftp chroot), restore test, pull to home | Both VPS + home |

## Quick start

```bash
# on the new VPS (Ubuntu 24.04, aarch64)
git clone https://github.com/luonghongthuan/oracle-free-server-kit && cd oracle-free-server-kit
sudo server/bootstrap.sh
sudo tailscale up
# test `ssh ubuntu@<tailnet-ip>` from your laptop, then delete the port 22 rule from the Security List

# on your laptop
DRY_RUN=1 oci/apply-guards.sh DEFAULT you@example.com   # read what it will create
oci/apply-guards.sh DEFAULT you@example.com
cp -r claude/skills/vps-check ~/.claude/skills/
VPS_HOSTS="vps-a" bash ~/.claude/skills/vps-check/scripts/check.sh
```

## What was tested (December 2026)

- `claude/skills/vps-check` against two real A1 boxes (4 OCPU / 24 GB each, Ubuntu 24.04): 34 OK, 0 warnings.
- `watchdog/watchdog.py` against a real PAYG tenancy with instance principal auth: cost 0, no issues.
- `oci/apply-guards.sh` with `DRY_RUN=1` against a tenancy that already has the guards: all four found.
- `server/bootstrap.sh`, `server/open-port.sh`, `vpn/wireguard/setup-wg.sh` (handshake, ping and internet through the tunnel),
  `web/install-caddy.sh` + `caddy adapt` on the example, and the whole backup chain, with the receiver append-only (sftp allow-list: rm, chmod, rename, overwrite, links and mkdir refused; new files accepted; rerun replaces an older Match block) (`setup-sender.sh`, `setup-receiver.sh`,
  `vps-backup`, `xbackup-push`, the sftp-only chroot, `restore-test.sh`) in two throwaway Ubuntu 24.04 containers on an A1 host.
- Not run end to end: `vpn/exit-node.sh` (needs approval in the Tailscale admin console) and `hosting/incus-new-app.sh`.

## Free tier, read this first

Oracle's Always Free page (checked December 2026) lists the A1 allowance as 1,500 OCPU hours and 9,000 GB hours a month,
"equivalent to 2 OCPUs and 12 GB", plus 200 GB of block storage, 5 volume backups and 10 TB outbound a month, all in your
home region. The watchdog defaults to that pool. My own tenancies are Pay As You Go and run 4 OCPU / 24 GB at a measured
cost of 0; if you do the same, set `a1_pool_ocpu_h` / `a1_pool_gb_h` in the config to what your own Cost Analysis shows,
and let the budget alert tell you if that changes.

MIT licence.
