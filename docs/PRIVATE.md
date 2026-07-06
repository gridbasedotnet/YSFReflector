# Making it private

YSF has **no built-in authentication**. A "private" reflector is one that (1) strangers
can't *find* and (2) strangers can't *reach* or *use*. You get there with three
independent layers — use at least the first two.

## Layer 1 — Stay unlisted (can't be found)

Simply **do not register** your reflector at the public registry (`dvref.com`). If it's
not registered, it never appears in the `YSFHosts.txt` that every Pi-Star/WPSD downloads,
so nobody stumbles onto it. Members reach it only via the **custom host entry** you hand
them (`examples/YSFHosts.txt.entry`).

This alone is "security by obscurity" — necessary but not sufficient. Add Layer 2.

## Layer 2 — Restrict who can reach the port (can't connect)

This is the real gate. Two good options:

### Option A — VPN / mesh (recommended)

Put the reflector on a private overlay network (**Tailscale**, WireGuard, ZeroTier, …)
and allow the UDP port **only on that interface**. Then only devices you've admitted to
the VPN can even send a packet to the reflector.

- Each member installs the VPN client on their hotspot and joins your network.
- Their custom host entry points at the reflector's **VPN IP** (e.g. a `100.x`
  Tailscale address), not a public one.
- **Adding a member = admitting their node to the VPN. Removing access = removing their
  node.** That is your membership control, and only you hold it.
- Bonus: no public port-forward, no exposure to internet scanners at all.

Example (allow the port only on the tailnet interface, deny elsewhere):

```bash
# adjust interface name to your VPN (e.g. tailscale0, wg0)
sudo ufw allow in on tailscale0 to any port 42000 proto udp
# do NOT add a public 'ufw allow 42000/udp'
```

### Option B — Public port-forward + source allow-list

If you must run it on a public IP (so non-VPN hotspots can connect), forward the UDP port
and restrict **source IPs** to your known members at the firewall. This is brittle
(members on dynamic IPs break) and exposes the port to scanning. Prefer Option A.

## Layer 3 — App-level allow-list (can't use, even if they reach it)

The reflector's own `deny.db` gives belt-and-suspenders control, independent of the
network. Set **whitelist-only mode** in `YSFReflector.ini`:

```ini
[Block List]
CheckRE=-1
```

Then list **only your group's callsigns** in `/etc/ysf-reflector/deny.db` — one
`AL:` line per member, using the **bare base callsign only**:

```
AL:W1ABC
AL:K2DEF
AL:N0CALL
```

> **Important — whitelist the base call, not a suffix.** Before checking the list the
> reflector strips any SSID/suffix (`-7`, `/P`, …) from the incoming callsign. So
> `AL:W1ABC` already admits `W1ABC`, `W1ABC-7`, `W1ABC/P`, etc. — and, conversely, a
> member listed **only** as `AL:W1ABC-7` is **rejected** (the lookup strips it to
> `W1ABC`, which isn't listed). Always list the bare base call; never add `-N` variants.

With `CheckRE=-1`, every callsign **not** on the `AL:` list is rejected — so even if
someone reached the port, an un-listed callsign can't key up. (In the default `CheckRE=1`
mode you instead *black*list bad actors with `CS:`, `GW:`, `IP:` rules.) Restart after
editing:

```bash
sudo systemctl restart ysf-reflector
```

## The one legal thing to remember

If radios transmit over the air on your link, it's amateur radio and you **can't encrypt
or scramble** the audio to hide it — 47 CFR §97.113 bars obscuring a transmission's
meaning. Privacy here comes from **unlisted + access-restricted**, never encryption. And
"private" means *only your group can participate*, not *nobody can ever hear the RF* — a
listener near any node with the right radio still can. (Purely over IP, with no
transmitter, none of this applies — it's just software talking.)

## Recommended private setup, in one breath

Unlisted (don't register) **+** reflector reachable only over your Tailscale/WireGuard
network **+** `CheckRE=-1` with your members' callsigns in `deny.db`. That's three locks:
they can't find it, can't reach it, and can't use it.
