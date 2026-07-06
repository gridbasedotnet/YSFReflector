# Setup — stand up your reflector with this repo

Follow-along guide. ~10 minutes on a fresh Linux box. If you want the theory first, read
`CONCEPTS.md`.

## 0. Prerequisites

- A Linux host reachable by your members: a small VPS, a Raspberry Pi, or a home server.
  Debian/Ubuntu/Raspberry Pi OS are the tested paths; anything with **systemd** and
  **python3 ≥ 3.6** works. (The installer auto-patches for Python < 3.11.)
- Root / sudo on that host.
- **No pip packages needed** — the reflector uses only the Python standard library.
- A plan for reachability:
  - **Private (recommended):** members reach the host over a VPN/tailnet. Nothing is
    exposed to the public internet. See `PRIVATE.md`.
  - **Public:** you'll port-forward a UDP port and register at `dvref.com`.

## 1. Get the code

```bash
git clone https://github.com/gridbasedotnet/YSFReflector.git
cd YSFReflector
```

The upstream reflector daemon is bundled under `vendor/pYSFReflector/` — no submodules,
no network needed at install time.

## 2. Install

**Option A — configure inline (fastest):**

```bash
sudo YSF_ID=54321 YSF_NAME=MYLINK YSF_DESC="My private link" YSF_PORT=42000 ./install.sh
```

- `YSF_ID` — any unused 5-digit number for a private reflector (don't register it).
- `YSF_NAME` — ≤16 chars; this is what members dial/select. Make it unique.
- `YSF_PORT` — UDP port (default 42000 if omitted).

**Option B — install now, configure after:**

```bash
sudo ./install.sh
sudo nano /etc/ysf-reflector/YSFReflector.ini    # set Id / Name / Description
sudo systemctl start ysf-reflector
```

What the installer does (idempotent — safe to re-run):

| Item | Path |
|---|---|
| Reflector program | `/opt/ysf-reflector/` |
| Config | `/etc/ysf-reflector/YSFReflector.ini` |
| Access list | `/etc/ysf-reflector/deny.db` |
| Logs (daily, UTC) | `/var/log/YSFReflector/YSFReflector-YYYY-MM-DD.log` |
| systemd unit | `/etc/systemd/system/ysf-reflector.service` (enabled) |
| Runs as user | `mmdvm` (override with `YSF_USER=`) |

It also creates the service user, applies the Python-<3.11 compatibility patch if needed,
enables the service on boot, and installs the **web dashboard**. It will **not** start the
reflector while the config still has `@@` placeholders.

### From here on, you can just use the dashboard

The easiest path is the local web GUI — name your reflector, pick who can connect, open the
port, and copy your hand-out line, all in a browser. It's localhost-only; reach it with an
SSH tunnel:

```bash
ssh -L 8073:127.0.0.1:8073 <user>@<reflector-host>   # then open http://127.0.0.1:8073
```

Everything below is the **command-line equivalent** if you'd rather not use the GUI. GUI
walkthrough: [`DASHBOARD.md`](DASHBOARD.md).

## 3. Open the port (you do this — the installer never touches your firewall)

The reflector listens on your UDP port but is unreachable until you allow it:

```bash
sudo ufw allow 42000/udp                 # ufw
# or firewalld:
sudo firewall-cmd --add-port=42000/udp --permanent && sudo firewall-cmd --reload
```

For a **private** reflector, allow the port only on your VPN/tailnet interface, not the
public internet — `PRIVATE.md` shows how.

## 4. Verify it's alive

```bash
./scripts/healthcheck.sh
```

You want to see: service **active**, something **listening on UDP <port>**, and a log
file for today. On a fresh reflector with nothing connected yet, the "linked gateways"
line is empty — that's normal.

Manual checks:

```bash
systemctl status ysf-reflector
sudo ss -lunp | grep 42000
sudo tail -f /var/log/YSFReflector/YSFReflector-$(date -u +%F).log
```

## 5. Point a hotspot/gateway at it

Give each member the custom host-list entry (full walkthrough in
`examples/YSFHosts.txt.entry`):

```
54321;MYLINK;My Private Link;<REFLECTOR_IP>;42000;000;
```

`<REFLECTOR_IP>` is whatever address that member's hotspot uses to reach your box (LAN IP
if same network, VPN/tailnet IP if remote). On **Pi-Star / WPSD** they put that line in
`/root/YSFHosts.txt` (survives host-file updates) and set `Startup=MYLINK` in
`/etc/ysfgateway`, then restart the gateway.

On the **radio**: hotspot frequency, simplex, **DN** mode, **DG-ID 00**. Key up — you're
on the reflector, and everything you say is relayed to every other linked node.

**No radio? (pure tinkering)** A software client like **DroidStar** (PC/phone) connects
straight over IP — pick "YSF", enter your reflector's host/IP and port (the same values as
the host-list entry), and connect. No hotspot, no RF, no transmitter.

## 6. Day-to-day

```bash
sudo systemctl restart ysf-reflector       # after editing the .ini or deny.db
./scripts/healthcheck.sh                    # status + who's linked
sudo DAYS=30 ./scripts/prune-logs.sh        # tidy old daily logs (FileRotate=1 mode)
```

Uninstall: `sudo ./uninstall.sh` (keeps config+logs) or `sudo ./uninstall.sh --purge`.

Stuck? See `GOTCHAS.md` — it covers the handful of things that actually trip people up.
