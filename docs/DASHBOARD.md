# The web dashboard

`install.sh` sets up a small **web GUI** so that after the one-time install you can run
everything from a browser — no config files, no CLI. It's plain Python standard library
(no extra dependencies) and is **bound to `127.0.0.1` only**.

## Reaching it

The GUI listens on `http://127.0.0.1:8073` on the reflector host. Because it's
localhost-only, pick one way in:

| From | How |
|---|---|
| **On the box itself** | open `http://127.0.0.1:8073` |
| **Your laptop (SSH tunnel)** | `ssh -L 8073:127.0.0.1:8073 <user>@<reflector-host>` then open `http://127.0.0.1:8073` |
| **Over Tailscale** | on the host: `sudo tailscale serve --bg 8073` — then browse the host's MagicDNS name in your tailnet |

Change the port with `YSF_DASH_PORT=...` at install time; skip the dashboard entirely
with `YSF_DASHBOARD=0 sudo ./install.sh`.

## What you can do in it

- **Your reflector** — set Name / ID / Port / Description. (Name & port changes need a
  restart — there's a button.)
- **Who can connect?** — the plain-language version of `CheckRE`:
  - *Anyone with a valid-format callsign* (default)
  - *Only people on my allow-list* — with an add/remove callsign box
  - *No restriction — anyone/anything* (warns you)
- **Allow-list editor** — add/remove callsigns (use the **bare base call**; suffixes like
  `-7` are covered automatically — see `PRIVATE.md`).
- **Link status** — who's connected right now + recent calls, live from the log.
- **Let people reach it** — your firewall's exact "open the port" command (with a
  reachability check), plus Tailscale status and guidance.
- **Hand-out lines** — the ready-to-paste host-entry line for each of your reachable
  addresses (LAN / Tailscale), with copy buttons.
- **Setup guide** — a checklist that ticks itself off as you go.

## Security model

The dashboard can edit the reflector's config and restart it, so it's deliberately narrow:

- **Localhost bind.** It never listens on a public or LAN interface. Remote access is via
  your own SSH tunnel or `tailscale serve` — both authenticated by *you*.
- **Runs unprivileged.** Same system user as the reflector (`mmdvm`). The installer makes
  only `/etc/ysf-reflector/` group-writable so the GUI can edit its own config; it can
  touch nothing else.
- **One sudo rule.** A single `sudoers.d` entry lets it run *only*
  `systemctl start|stop|restart ysf-reflector.service` — nothing more.
- **Token-gated.** All data (`/api/status`) and every action require a per-install token
  (auto-generated, stored `0640` at `/etc/ysf-reflector/dashboard.token`). The page does
  **not** contain the token — you supply it once via the URL fragment the installer prints
  (`http://127.0.0.1:8073/#<token>`) or the unlock prompt, and the browser keeps it for the
  session. So merely being able to *load* the page — another local user, another tailnet
  node under `tailscale serve` — is **not** enough to read status or change anything. The
  server also checks the `Host` header (anti-rebind), validates every input (callsign / name
  / id / port patterns), compares the token in constant time, and never passes input to a
  shell.
- One deliberate trade-off: the dashboard unit does **not** set `NoNewPrivileges`
  (that would block its one allowed `sudo systemctl restart`). Everything else in the unit
  is hardened (`ProtectSystem=full`, `ProtectHome`, `PrivateTmp`, a single
  `ReadWritePaths`).

Do **not** expose the dashboard publicly (no `tailscale funnel`, no port-forward, no
`0.0.0.0` bind). It's an admin panel.

## Troubleshooting

- Not loading over the tunnel? Confirm the service is up:
  `systemctl status ysf-reflector-dashboard` and `journalctl -u ysf-reflector-dashboard -n 40`.
- "Restart" button does nothing? The `sudoers` rule may have failed validation at install
  (the installer warns if so). Edit config in the GUI, then restart by hand:
  `sudo systemctl restart ysf-reflector`.
- Blank/"error" status? The reflector may not be configured yet — set Name/ID and save.
