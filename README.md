# YSFReflector — your own private YSF (C4FM) reflector, the easy way

Clone it, run one script, and you have a self-hosted **Yaesu System Fusion** reflector —
a private **RoIP** (radio-over-IP) voice bridge you fully control. After install, everything
is driven from a small **local web dashboard**: name your reflector, choose who can connect,
watch who's linked, and copy the exact line to hand out. Connect with real **C4FM radios**,
or with a **software client** (e.g. DroidStar) for pure no-radio tinkering.

> **Know your local RF laws.** If you connect **radios transmitting over the air**, that's
> amateur radio — licensed operators, own callsigns, and (in the US) **no encryption**
> (47 CFR §97.113). Used purely over IP (software clients, no transmitter) it's just apps
> talking on a network. Either way, how you use it is on you — see [Legal](#legal).

## What this is

This repo wraps the excellent **[iu5jae/pYSFReflector]** (a Python 3 YSF reflector) with:

- a **local web dashboard** to run the whole thing from a browser
  ([`docs/DASHBOARD.md`](docs/DASHBOARD.md)) — localhost-only, no dependencies,
- a one-command **installer** (systemd service, service user, log dir, config, dashboard — idempotent),
- an **automatic Python-<3.11 compatibility patch** (the `datetime.UTC` gotcha),
- a **genericized, commented config** template + access-list template,
- a **health-check** script and a **log-pruner**,
- guides for the **theory** ([`docs/CONCEPTS.md`](docs/CONCEPTS.md)), **setup**
  ([`docs/SETUP.md`](docs/SETUP.md)), **making it private**
  ([`docs/PRIVATE.md`](docs/PRIVATE.md)), and **gotchas** ([`docs/GOTCHAS.md`](docs/GOTCHAS.md)).

The reflector daemon itself is **vendored** under `vendor/pYSFReflector/` (pinned, so
`git clone` + install works offline — no submodules).

## Quickstart

```bash
git clone https://github.com/gridbasedotnet/YSFReflector.git
cd YSFReflector
sudo ./install.sh              # installs the reflector AND the web dashboard
```

Then open the dashboard and do everything else in the browser. It's localhost-only, so
reach it from your laptop with an SSH tunnel:

```bash
ssh -L 8073:127.0.0.1:8073 <user>@<reflector-host>   # then browse http://127.0.0.1:8073
```

In the GUI: set your **Name + ID**, choose **who can connect**, open the **UDP port** (or
connect Tailscale), and copy the **hand-out line** for your group. Full walkthrough:
[`docs/SETUP.md`](docs/SETUP.md) · GUI details: [`docs/DASHBOARD.md`](docs/DASHBOARD.md).

Prefer the command line? Pass it all up front instead:
```bash
sudo YSF_ID=54321 YSF_NAME=MYLINK YSF_DESC="My private link" YSF_PORT=42000 ./install.sh
```

## What gets installed where

| Item | Path |
|---|---|
| Reflector program | `/opt/ysf-reflector/` |
| Config | `/etc/ysf-reflector/YSFReflector.ini` |
| Access list (allow/deny) | `/etc/ysf-reflector/deny.db` |
| Daily UTC logs | `/var/log/YSFReflector/YSFReflector-YYYY-MM-DD.log` |
| systemd service (enabled) | `ysf-reflector.service` |
| Runs as | system user `mmdvm` (override: `YSF_USER=`) |

Requirements: Linux with **systemd** and **python3** (≥3.11 ideal; older is auto-patched).
**No pip dependencies** — standard library only.

## Make it private (three locks)

1. **Unlisted** — don't register it; strangers can't find it.
2. **Access-restricted** — put it behind a VPN/tailnet (or a source-limited port-forward)
   so only your nodes can reach the UDP port.
3. **Allow-list** — `CheckRE=-1` + your members' callsigns in `deny.db`, so only listed
   calls can key up.

Details and commands: **[`docs/PRIVATE.md`](docs/PRIVATE.md)**.

## Uninstall

```bash
sudo ./uninstall.sh            # remove service + program, keep config & logs
sudo ./uninstall.sh --purge    # also remove config, logs, and the service user
```

## How it works (30-second version)

A YSF reflector is a UDP conference bridge: a hotspot/gateway sends it a C4FM stream and
it relays that stream to every other connected node. It has no radio of its own — each
member's hotspot + radio provides the RF. See [`docs/CONCEPTS.md`](docs/CONCEPTS.md).

## Credits & license

- Bundled reflector daemon: **[iu5jae/pYSFReflector]** by Antonio Matraia (IU5JAE) —
  **GPL-3.0**. A Python 3 port of the original **[G4KLX YSFReflector]** by Jonathan
  Naylor (G4KLX). Full attribution and the exact pinned commit are in
  [`NOTICE.md`](NOTICE.md).
- This wrapper (installer, config templates, scripts, docs) is also **GPL-3.0** — see
  [`LICENSE`](LICENSE). Not affiliated with or endorsed by Yaesu, G4KLX, or IU5JAE.

## References

- G4KLX original YSF software (C++): <https://github.com/g4klx/YSFClients>
- pYSFReflector (vendored here, single-stream): <https://github.com/iu5jae/pYSFReflector>
- pYSFReflector3 (multi-stream / DG-ID variant): <https://github.com/iu5jae/pYSFReflector3>
- YSFGateway & the `YSFHosts.txt` format: <https://github.com/g4klx/YSFClients/tree/master/YSFGateway>
- Public reflector registry (leave private ones off this): <https://dvref.com/ysf/new>
- Pi-Star: <https://www.pistar.uk/> · WPSD (modern fork): <https://w0chp.radio/wpsd/>
- Yaesu — What is System Fusion (C4FM): <http://systemfusion.yaesu.com/what-is-system-fusion/>
- C4FM / DN primer: <https://www.besthamradio.com/yaesu-system-fusion-c4fm-and-wires-x-a-beginners-guide/>
- DG-ID setup: <https://newenglanddigitalradio.com/wordpress/index.php/yaesu-dg-id-setup/>
- 47 CFR §97.113 (no encryption): <https://www.law.cornell.edu/cfr/text/47/97.113>

## Legal

This is a networking tool. **The moment you key a radio on the air through it, that's
amateur radio** — in the US and most places that means a valid license, your own callsign,
and **no encryption** (47 CFR §97.113(a)(4) bars "messages encoded for the purpose of
obscuring their meaning"), so keep a private link **unlisted and access-controlled, not
encrypted**. Used purely over IP — software clients, no transmitter — no license is
involved; it's apps on a network. Either way, **you** are responsible for how you use it
and for the rules where you are.

[iu5jae/pYSFReflector]: https://github.com/iu5jae/pYSFReflector
[G4KLX YSFReflector]: https://github.com/g4klx/YSFClients
