# YSFReflector — agent guide

## What this is

A public, GPL-3.0 installer + wrapper that turns any systemd Linux host into a private Yaesu
System Fusion (C4FM) reflector: a UDP voice conference bridge for ham hotspots/radios or software
clients (e.g. DroidStar). It wraps the vendored `iu5jae/pYSFReflector` daemon with a one-command
idempotent installer, a localhost-only web dashboard, config templates, a health check, a log
pruner, and docs written for tinkerers. Audience: anyone who clones it from GitHub, so keep it
generic: no Gridbase-specific hosts, callsigns or IPs in the repo.

## Stack and commands

Bash (installer, scripts) + Python 3 standard library only (daemon, dashboard). No pip deps, no
build step, no tests, no CI.

- Install (on the target host, as root): `sudo ./install.sh`. Settings via env:
  `YSF_ID`, `YSF_NAME`, `YSF_DESC`, `YSF_PORT` (default 42000), `YSF_USER` (default `mmdvm`),
  `YSF_GROUP`, `YSF_DASHBOARD` (1, set 0 to skip GUI), `YSF_DASH_PORT` (default 8073).
- Uninstall: `sudo ./uninstall.sh` (keeps config/logs) or `sudo ./uninstall.sh --purge`.
- Health: `scripts/healthcheck.sh`. Log pruning: `scripts/prune-logs.sh`.
- Dashboard for local testing: `dashboard/server.py` honours `YSF_CONF_DIR`, `YSF_LOG_DIR`,
  `YSF_SERVICE`, `YSF_DASH_BIND`, `YSF_DASH_PORT`, `YSF_DASH_NOSUDO`.
- Reach the dashboard remotely only by SSH tunnel: `ssh -L 8073:127.0.0.1:8073 <user>@<host>`.
- Don't run `install.sh` / `uninstall.sh` on Mint or any rack host unless the operator asks: they
  create users, systemd units and a sudoers drop-in.

## Layout

- `install.sh`, `uninstall.sh` — installer/remover (templates use `@@TOKENS@@` placeholders).
- `vendor/pYSFReflector/` — **verbatim upstream copy**, pinned in `vendor/pYSFReflector.COMMIT`.
- `dashboard/` — `server.py` (stdlib HTTP server) + `index.html` (Windows 98 theme).
- `config/` — `YSFReflector.ini.example`, `deny.db.example`.
- `systemd/` (reflector + dashboard units), `sudoers.d/` (dashboard may only restart the service),
  `logrotate.d/`, `scripts/`, `examples/YSFHosts.txt.entry`.
- `docs/` — `CONCEPTS.md`, `SETUP.md`, `PRIVATE.md`, `DASHBOARD.md`, `GOTCHAS.md`. `NOTICE.md` — attribution.

Installed paths: `/opt/ysf-reflector/`, `/etc/ysf-reflector/` (`YSFReflector.ini`, `deny.db`,
`dashboard.token`), `/var/log/YSFReflector/`, `ysf-reflector.service`.

## Where it runs

Any systemd Linux host (VPS, Pi, home server). Which Gridbase host, if any, runs it is not stated
in the repo (unknown); check `/home/gridbase/Homeserver/docs/agent-index.yml`.

## Secrets

- `/etc/ysf-reflector/dashboard.token` — generated at install, the dashboard's real credential.
  Never print or commit it.
- Filled-in `YSFReflector.ini`, `deny.db`, `*.local.ini` are gitignored: they hold reflector ID,
  IPs and members' callsigns. Keep real ones out of git.

## Gotchas

- 🛑 **Amateur radio rules.** Over-the-air use needs licensed operators with their own callsigns,
  and US rules forbid encryption (47 CFR §97.113). Never add encryption or obscured-content
  features for RF use; keep the "know your local RF laws" warning.
- Never edit `vendor/pYSFReflector/`. The Python <3.11 `datetime.UTC` patch is applied by
  `install.sh` to the **installed** copy only. Updating the vendor copy: re-copy upstream, update
  `.COMMIT` and `NOTICE.md`.
- The installer deliberately never touches the firewall; "nobody can connect" is usually the UDP port.
- Dashboard must stay localhost-bound with Host-header checks (anti DNS rebinding) and the token.
- `.gitattributes` forces LF: don't introduce CRLF into scripts.
- Keep the install idempotent (safe to re-run).

Global rules: see ~/.config/opencode/AGENTS.md and ~/.claude/CLAUDE.md.
