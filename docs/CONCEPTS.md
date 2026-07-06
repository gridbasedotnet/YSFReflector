# Concepts — what a YSF reflector actually is

Read this once before you build. It's the mental model; `SETUP.md` is the button-pushing.

## The radio side: C4FM / System Fusion

**System Fusion** is Yaesu's digital-voice system. On the air it uses **C4FM** (4-level
FSK). The mode you'll use for voice is **DN** ("Digital Narrow" / V/D) — that's normal
digital voice with a bit of error correction and slow data. (There's also a wide
voice/data mode and an analog-FM fallback; you don't need them here.)

- **DG-ID** ("Digital Group ID", 00–99) is a group selector layered on top. **DG-ID 00**
  means "hear/transmit to everyone" on the current link. Higher numbers segregate groups
  that share the same infrastructure. For a simple private reflector, everyone uses
  **DG-ID 00**.

## The three boxes: radio → hotspot/gateway → reflector

```
   your radio  ──RF──►   hotspot          ──IP/UDP──►   REFLECTOR
   (C4FM DN)             (Pi + MMDVM hat,               (this software,
                          runs a "YSF gateway")          on a Linux box)
```

- **Reflector** (what this repo installs): a small server that receives a C4FM stream
  from one connected node and **relays it to every other connected node**. It's a
  conference bridge. It has **no radio** — it only speaks UDP. That's why it can live on
  any Linux box (VPS, Raspberry Pi, home server).
- **Gateway** (a.k.a. YSFGateway, part of Pi-Star/WPSD): the piece on a *hotspot* that
  takes the RF the hotspot's modem decodes and forwards it to a reflector over IP. It
  picks which reflector from a **host list**.
- **Hotspot**: a Raspberry Pi + an **MMDVM modem board** (the board is what does the
  actual RF; a Pi alone cannot). It runs Pi-Star or WPSD, which contains the gateway.

So: **you** run a reflector; **each member** runs their own hotspot+radio and points
their gateway at your reflector. A repeater with a YSF gateway can point at it too.

> **No radio? Fine for tinkering.** A software client like **DroidStar** (runs on a
> PC/phone) connects straight to the reflector over IP — no hotspot, no RF, no
> transmitter. Same reflector, same host-list entry. This is the easiest way to just
> experiment with the plumbing.

## How gateways find a reflector: the host list

Every Pi-Star/WPSD hotspot downloads a big `YSFHosts.txt`. Each line is:

```
Id;Name;Description;IP;Port;Options;
```

Public reflectors register (today at **DVRef**, `dvref.com`) so they appear in that
downloaded list. A **private** reflector deliberately **does not register** — so members
add a **custom** host-list entry pointing straight at your reflector's IP+port. See
`examples/YSFHosts.txt.entry`.

## RoIP — "Radio over IP"

The umbrella term for exactly this: audio that starts as RF, crosses the internet as IP
packets, and comes back out as RF somewhere else. A YSF reflector is one flavor of RoIP.
DMR (BrandMeister/TGIF), D-STAR (REF/XLX), P25, and NXDN are others — all independent
networks; a YSF reflector only bridges YSF.

## Ports & protocol, briefly

- The reflector listens on **one UDP port** (this repo defaults to **42000**, the common
  YSF default; pick any free port). All gateways target that port.
- It's **UDP**, so for members outside your LAN you need either a **port-forward** (public
  reflector) or, much better for privacy, a **VPN/tailnet** so only your nodes can reach
  the port (see `PRIVATE.md`).
- YSF itself has **no password/authentication**. Access control is (a) who can reach the
  port at the network layer and (b) the reflector's own callsign allow/deny list.

## Reflector software family (what you're installing)

- **G4KLX YSFReflector** — Jonathan Naylor's original C++ implementation; the reference.
- **iu5jae/pYSFReflector** — a Python 3 single-stream reimplementation (Antonio Matraia,
  IU5JAE). Config-compatible with G4KLX, adds callsign-regex + allow/deny controls.
  **This repo vendors pYSFReflector** — it's simple and perfect for a private link.
- **iu5jae/pYSFReflector3** — a multi-stream / DG-ID-managed sibling. Use that one
  instead only if you need several DG-ID-segregated streams on one instance.

## Legal / responsibility

If you connect **radios transmitting over the air**, this is amateur radio: licensed
operators, own callsigns, and (US) **no encryption or obscuring** of a message's meaning
(47 CFR §97.113). So a "private" link means **unlisted + access-controlled**, never
*encrypted* — restrict who can connect, don't scramble the audio. Used purely over IP
(software clients, no transmitter) no license is involved; it's just apps on a network.
Either way, knowing the rules where you are is on you.

→ Links for all of the above are in the main `README.md` (References).
