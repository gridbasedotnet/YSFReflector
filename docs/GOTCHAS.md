# Gotchas & troubleshooting

The short list of things that actually bite people, and how to fix them.

## `AttributeError: module 'datetime' has no attribute 'UTC'`
The bundled reflector uses `datetime.UTC`, which only exists on **Python ≥ 3.11**. On an
older host (e.g. Raspberry Pi OS Bullseye / Python 3.9–3.10) it crashes on startup.
- **`install.sh` auto-patches this** (rewrites `datetime.UTC` → `datetime.timezone.utc`
  in the installed copy) when it detects Python < 3.11.
- If you run the daemon by hand from somewhere else, apply the same `sed` yourself, or
  upgrade Python.

## It's running but nobody can connect
Almost always the **firewall / UDP port**. The installer deliberately never touches your
firewall.
- Confirm it's listening: `sudo ss -lunp | grep <port>`.
- Allow the UDP port (`ufw allow <port>/udp`, or the firewalld/nft equivalent).
- It's **UDP**, not TCP — a TCP rule does nothing.
- Remote members outside your LAN also need a path to the port: a **port-forward** (public)
  or the **VPN/tailnet** (private — see `PRIVATE.md`). No path = no connection.
- The member's host entry must use the address *they* can reach the reflector at (LAN vs
  VPN vs public), and the **same port** you configured.

## The reflector "starts" but immediately keeps restarting
`journalctl -u ysf-reflector -n 40` shows why. Common causes:
- Log directory not writable by the service user → the installer creates
  `/var/log/YSFReflector` owned by `mmdvm`; if you changed `FilePath`, fix ownership.
- A syntax error you introduced in `YSFReflector.ini` (e.g. a non-numeric `Port`).
- **A `%` in `Name` or `Description`.** The config parser treats `%` specially, so a
  value like `50% power link` makes the daemon log the opaque `Unable to read
  configuration file` and exit — and with `Restart=always` that becomes a silent restart
  loop. Remove the `%` (or the installer will `%`-escape values it substitutes). Any
  cryptic "Unable to read configuration file" almost always means a bad character in the
  `.ini`.

## A member selects the reflector but hears nothing / can't be heard
- **DG-ID mismatch.** Everyone should use **DG-ID 00** for an open private link. A
  nonzero Rx/Tx DG-ID on the radio will mute them relative to DG-ID-00 traffic.
- **Wrong mode.** The radio must be in **DN** (digital narrow), not analog FM or DW.
- **Name collision.** The `Name` in your host entry must be unique in that hotspot's host
  list, or the gateway may link the wrong thing. Pick a distinctive `Name`.

## `Id` and `Name` questions
- **Private/unlisted:** pick any unused 5-digit `Id` and a short `Name`; **don't**
  register. Two private reflectors that never share members can even reuse an Id — but
  keep the `Name` unique within any host list where both appear.
- **Public:** you **must** register the `Id`+`Name` at **`dvref.com`** (the old
  `register.ysfreflector.de` shut down in 2025-06-01). Unregistered public reflectors
  collide.

## Port already in use
Another digital-voice service (or a second reflector) may hold the port. Pick a different
free UDP port in `YSFReflector.ini` and update every host entry to match.

## Logs pile up forever
With `FileRotate=1` (default) the program writes a **new dated file every day** and never
deletes old ones. Run `scripts/prune-logs.sh` (cron it) to trim them, **or** set
`FileRotate=0` for a single growing file and install `logrotate.d/ysf-reflector`.

## Clock / timestamps look wrong
Log timestamps are **UTC** by design. If they're wildly off, your host clock is wrong —
`timedatectl` / enable NTP. (Bad time can also confuse rotation.)

## NAT / reachability for public members
Home-hosted public reflectors need the UDP port forwarded to the reflector host, and some
carrier-grade-NAT / symmetric-NAT setups will still block inbound UDP. If you can't get a
clean forward, use the VPN approach in `PRIVATE.md` instead — it sidesteps NAT entirely.

## Multiple DG-ID streams / aliasing
`pYSFReflector` (bundled here) is **single-stream**. If you need several DG-ID-segregated
streams or one instance presenting as several virtual reflectors, use
**`iu5jae/pYSFReflector3`** instead (linked in the README).

## Still stuck?
- `journalctl -u ysf-reflector -f` while a member tries to connect — you'll see the
  gateway appear (or be rejected by `deny.db`).
- Check `deny.db`: in whitelist mode (`CheckRE=-1`) a callsign missing an `AL:` line is
  rejected — that's the #1 "why can't my friend connect" cause once Layer 3 is on.
