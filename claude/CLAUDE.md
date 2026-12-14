# Servers (paste into ~/.claude/CLAUDE.md or a project CLAUDE.md)

## Oracle VPS
- Two boxes, reached only over Tailscale with the SSH aliases `vps-a` and `vps-b` (user `ubuntu`, sudo).
  Public port 22 is closed in the Security List; `vps-a-public` exists for emergencies only.
- Before changing anything on either box, run the `vps-check` skill and read its output.
- Read-only by default. Ask first for anything destructive, anything with downtime, or anything that can cost money.
- Never create an instance, never add block storage above 200 GB per tenancy, never raise VPUs, never
  create volume backups. The free tier is the whole point; the watchdog alerts if any of this changes.
- Long jobs over SSH (apt upgrade, incus move, docker build) run under `systemd-run --unit=<name>`,
  because a Tailscale restart drops the session.
- Before moving a container or a path, grep /usr/local/bin, /etc/systemd/system and cron for the old path,
  then run `sudo systemctl start vps-backup` and check the archive.
- Never print secrets. Tokens live in files with mode 600 on the server; refer to them by path.
