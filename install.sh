#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# install.sh — set up a private YSF (C4FM) reflector as a systemd service.
set -euo pipefail

usage() {
  cat <<'EOF'
Set up a private YSF (C4FM) reflector as a systemd service.

Usage:
  sudo ./install.sh                    # install with placeholders; edit config, then start
  sudo YSF_ID=54321 YSF_NAME=MYLINK \
       YSF_DESC="My private link" YSF_PORT=42000 ./install.sh   # fully configured, auto-starts

Env vars:
  YSF_ID     5-digit reflector id (00001-99999). Unlisted? pick any unused number.
  YSF_NAME   reflector name, <=16 chars (shown on gateways). e.g. MYLINK
  YSF_DESC   free-text description (defaults to YSF_NAME). Do NOT use '%'.
  YSF_PORT   UDP listen port (default 42000).
  YSF_USER   service user (default: mmdvm). YSF_GROUP defaults to YSF_USER.

Provide at least YSF_ID and YSF_NAME for the service to auto-start; otherwise the
reflector installs in "edit-then-start" mode (fill in the .ini, then
`sudo systemctl start ysf-reflector`).

Flags:
  --force-config   overwrite an existing /etc/ysf-reflector/YSFReflector.ini
  -h | --help      show this help

Idempotent: safe to re-run. Config + deny.db are preserved unless --force-config.
EOF
}

APP_DIR=/opt/ysf-reflector
CONF_DIR=/etc/ysf-reflector
LOG_DIR=/var/log/YSFReflector
UNIT=/etc/systemd/system/ysf-reflector.service

YSF_USER=${YSF_USER:-mmdvm}
YSF_GROUP=${YSF_GROUP:-$YSF_USER}
YSF_PORT=${YSF_PORT:-42000}
YSF_DASHBOARD=${YSF_DASHBOARD:-1}     # set 0 to skip the web GUI
YSF_DASH_PORT=${YSF_DASH_PORT:-8073}  # localhost port for the web GUI
# Description defaults to the name, so a one-liner with just ID+NAME still auto-starts.
YSF_DESC=${YSF_DESC:-${YSF_NAME:-}}
FORCE_CONFIG=0

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR="$REPO_DIR/vendor/pYSFReflector"

c_g(){ printf '\033[32m%s\033[0m\n' "$*"; }
c_y(){ printf '\033[33m%s\033[0m\n' "$*"; }
c_r(){ printf '\033[31m%s\033[0m\n' "$*" >&2; }
die(){ c_r "ERROR: $*"; exit 1; }

# Escape a value for safe use on the RHS of  sed 's|LHS|VALUE|' : backslash, the '&'
# back-reference, the '|' delimiter, and configparser's '%' interpolation character.
esc(){ printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g' -e 's/%/%%/g'; }

for arg in "$@"; do
  case "$arg" in
    --force-config) FORCE_CONFIG=1 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $arg (see --help)" ;;
  esac
done

# ---- preflight -------------------------------------------------------------
[ "$(id -u)" -eq 0 ] || die "run as root (sudo ./install.sh)"
PYBIN="$(command -v python3 || true)"
[ -n "$PYBIN" ] || die "python3 not found — install it first (apt install python3)"
[ -f "$VENDOR/YSFReflector" ] || die "vendored reflector missing at $VENDOR — did you clone the whole repo?"

PYV=$("$PYBIN" -c 'import sys;print("%d.%d"%sys.version_info[:2])')
c_g "==> using $PYBIN (python $PYV)"

if [ -n "${YSF_ID:-}" ]; then echo "$YSF_ID" | grep -Eq '^[0-9]{1,5}$' || die "YSF_ID must be 1-5 digits"; fi
echo "$YSF_PORT" | grep -Eq '^[0-9]{1,5}$' && [ "$YSF_PORT" -ge 1 ] && [ "$YSF_PORT" -le 65535 ] \
  || die "YSF_PORT must be 1-65535"

# ---- 1. service user -------------------------------------------------------
if ! getent group  "$YSF_GROUP" >/dev/null; then groupadd --system "$YSF_GROUP"; c_g "==> created group $YSF_GROUP"; fi
if ! getent passwd "$YSF_USER"  >/dev/null; then
  useradd --system -g "$YSF_GROUP" -s /usr/sbin/nologin -d /nonexistent "$YSF_USER"
  c_g "==> created system user $YSF_USER"
fi

# ---- 2. application files --------------------------------------------------
# Copy the daemon, but NOT the upstream sample ini/deny.db — the live config lives in
# /etc/ysf-reflector, and a stale unused copy under /opt only confuses people.
install -d -m 0755 "$APP_DIR"
cp -a "$VENDOR/." "$APP_DIR/"
rm -f "$APP_DIR/YSFReflector.ini" "$APP_DIR/deny.db"
chmod 0755 "$APP_DIR/YSFReflector"
c_g "==> installed reflector to $APP_DIR"

# ---- 3. python <3.11 compatibility patch (datetime.UTC -> timezone.utc) ----
# (Re-applied each run because step 2 re-copies the pristine vendored daemon first.)
if "$PYBIN" -c 'import sys;sys.exit(0 if sys.version_info>=(3,11) else 1)'; then
  c_g "==> python >=3.11, no datetime patch needed"
else
  sed -i 's/datetime\.UTC/datetime.timezone.utc/g' "$APP_DIR/YSFReflector"
  # GPLv3 §5(a): stamp the modified file with a dated notice.
  sed -i "2i # Modified $(date +%F) by the YSFReflector installer: datetime.UTC -> datetime.timezone.utc (Python <3.11 compatibility)." "$APP_DIR/YSFReflector"
  c_y "==> python <3.11: patched datetime.UTC -> datetime.timezone.utc"
fi

# ---- 4. config + blocklist -------------------------------------------------
install -d -m 0755 "$CONF_DIR"
if [ ! -f "$CONF_DIR/deny.db" ]; then
  install -m 0644 "$REPO_DIR/config/deny.db.example" "$CONF_DIR/deny.db"
  c_g "==> installed deny.db"
else
  c_y "==> keeping existing deny.db"
fi

if [ -f "$CONF_DIR/YSFReflector.ini" ] && [ "$FORCE_CONFIG" -eq 0 ]; then
  c_y "==> keeping existing YSFReflector.ini (use --force-config to overwrite)"
else
  tmp=$(mktemp)
  cp "$REPO_DIR/config/YSFReflector.ini.example" "$tmp"
  [ -n "${YSF_ID:-}"   ] && sed -i "s|@@ID@@|$(esc "$YSF_ID")|g"     "$tmp"
  [ -n "${YSF_NAME:-}" ] && sed -i "s|@@NAME@@|$(esc "$YSF_NAME")|g" "$tmp"
  [ -n "${YSF_DESC:-}" ] && sed -i "s|@@DESC@@|$(esc "$YSF_DESC")|g" "$tmp"
  sed -i "s|@@PORT@@|$(esc "$YSF_PORT")|g" "$tmp"
  install -m 0644 "$tmp" "$CONF_DIR/YSFReflector.ini"
  rm -f "$tmp"
  c_g "==> installed YSFReflector.ini"
fi

# ---- 5. log directory ------------------------------------------------------
install -d -o "$YSF_USER" -g "$YSF_GROUP" -m 0755 "$LOG_DIR"

# ---- 6. systemd unit -------------------------------------------------------
sed -e "s|@@USER@@|$(esc "$YSF_USER")|g" -e "s|@@GROUP@@|$(esc "$YSF_GROUP")|g" \
    -e "s|@@PYTHON@@|$(esc "$PYBIN")|g" \
    "$REPO_DIR/systemd/ysf-reflector.service" > "$UNIT"
systemctl daemon-reload
systemctl enable ysf-reflector.service >/dev/null 2>&1 || true
c_g "==> installed + enabled ysf-reflector.service"

# ---- 7. start (only if the real value lines are filled in) -----------------
# Gate on the value lines only — the .ini's comment header mentions @@TOKENS@@, which
# must NOT count as "unconfigured".
if grep -Eq '^(Id|Name|Description|Port)=.*@@' "$CONF_DIR/YSFReflector.ini"; then
  c_y "==> config still has placeholders — NOT starting yet."
  c_y "    Edit $CONF_DIR/YSFReflector.ini (set Id/Name/Description), then:"
  c_y "        sudo systemctl start ysf-reflector"
else
  systemctl restart ysf-reflector.service
  sleep 1
  systemctl is-active --quiet ysf-reflector.service \
    && c_g "==> reflector is RUNNING" \
    || c_r "reflector failed to start — check: journalctl -u ysf-reflector -n 40"
fi

# ---- 7b. web dashboard (optional; localhost-only GUI) ----------------------
DASH_UNIT=/etc/systemd/system/ysf-reflector-dashboard.service
DASH_SUDO=/etc/sudoers.d/ysf-reflector-dashboard
if [ "$YSF_DASHBOARD" != "0" ]; then
  echo "$YSF_DASH_PORT" | grep -Eq '^[0-9]{1,5}$' && [ "$YSF_DASH_PORT" -ge 1 ] && [ "$YSF_DASH_PORT" -le 65535 ] \
    || die "YSF_DASH_PORT must be 1-65535"
  install -d -m 0755 "$APP_DIR/dashboard"
  install -m 0644 "$REPO_DIR/dashboard/server.py"  "$APP_DIR/dashboard/server.py"
  install -m 0644 "$REPO_DIR/dashboard/index.html" "$APP_DIR/dashboard/index.html"
  # Let the unprivileged dashboard user edit the reflector config it manages.
  chgrp -R "$YSF_GROUP" "$CONF_DIR"
  chmod 0775 "$CONF_DIR"
  chmod 0664 "$CONF_DIR/YSFReflector.ini" "$CONF_DIR/deny.db"
  # GUI access token — the real credential for the dashboard. (Generated with Python's
  # `secrets`; a `tr|head` pipe would SIGPIPE-abort the installer under `set -o pipefail`.)
  if [ ! -s "$CONF_DIR/dashboard.token" ]; then
    "$PYBIN" -c 'import secrets;print(secrets.token_hex(20))' > "$CONF_DIR/dashboard.token"
  fi
  chown "$YSF_USER:$YSF_GROUP" "$CONF_DIR/dashboard.token"; chmod 0640 "$CONF_DIR/dashboard.token"
  # Narrow sudoers: the dashboard may (re)start ONLY the reflector — validated before install.
  SYSTEMCTL="$(command -v systemctl || echo /usr/bin/systemctl)"
  tmpsudo=$(mktemp)
  sed -e "s|@@USER@@|${YSF_USER}|g" -e "s|@@SYSTEMCTL@@|${SYSTEMCTL}|g" \
      "$REPO_DIR/sudoers.d/ysf-reflector-dashboard" > "$tmpsudo"
  if visudo -cf "$tmpsudo" >/dev/null 2>&1; then
    install -m 0440 "$tmpsudo" "$DASH_SUDO"; c_g "==> installed dashboard sudoers rule (restart-only)"
  else
    c_r "sudoers validation failed — GUI 'Restart' button disabled; restart by hand after config edits"
  fi
  rm -f "$tmpsudo"
  sed -e "s|@@USER@@|$(esc "$YSF_USER")|g" -e "s|@@GROUP@@|$(esc "$YSF_GROUP")|g" \
      -e "s|@@PYTHON@@|$(esc "$PYBIN")|g" -e "s|@@DASHPORT@@|${YSF_DASH_PORT}|g" \
      "$REPO_DIR/systemd/ysf-reflector-dashboard.service" > "$DASH_UNIT"
  systemctl daemon-reload
  systemctl enable  ysf-reflector-dashboard.service >/dev/null 2>&1 || true
  systemctl restart ysf-reflector-dashboard.service || c_r "dashboard failed to start — journalctl -u ysf-reflector-dashboard"
  c_g "==> web dashboard on http://127.0.0.1:${YSF_DASH_PORT} (localhost only)"
fi

# ---- 8. firewall reminder (printed, never auto-applied) --------------------
echo
c_y "FIREWALL: the reflector listens on UDP ${YSF_PORT}. It is NOT reachable until"
c_y "you allow that port for the peers who should connect. Examples (run yourself):"
if   command -v ufw          >/dev/null; then echo "    sudo ufw allow ${YSF_PORT}/udp"
elif command -v firewall-cmd >/dev/null; then echo "    sudo firewall-cmd --add-port=${YSF_PORT}/udp --permanent && sudo firewall-cmd --reload"
else echo "    (nftables) add:  udp dport ${YSF_PORT} accept   to your input chain"
fi
c_y "For a PRIVATE reflector, prefer allowing only your VPN/tailnet — see docs/PRIVATE.md."

if [ "$YSF_DASHBOARD" != "0" ]; then
  DASH_TOKEN=$(cat "$CONF_DIR/dashboard.token" 2>/dev/null || echo "")
  echo
  c_g "DASHBOARD (GUI): localhost-only for safety. From here on you can do everything in the browser."
  echo "  • On this machine:   http://127.0.0.1:${YSF_DASH_PORT}/#${DASH_TOKEN}"
  echo "  • From your laptop:  ssh -L ${YSF_DASH_PORT}:127.0.0.1:${YSF_DASH_PORT} <user>@<this-host>"
  echo "                       then open  http://127.0.0.1:${YSF_DASH_PORT}/#${DASH_TOKEN}"
  if command -v tailscale >/dev/null && tailscale ip -4 >/dev/null 2>&1; then
    echo "  • Over Tailscale:    sudo tailscale serve --bg ${YSF_DASH_PORT}   (then browse your MagicDNS name)"
  fi
  echo "  • Access token:      ${DASH_TOKEN}"
  c_y "    Keep that token private — it's the key to the control panel."
fi

echo
c_g "Done. Next:"
echo "  • Open the GUI (above) — set your name, choose who can connect, get your hand-out line."
echo "  • CLI health check:   ./scripts/healthcheck.sh"
echo "  • Make it private:    docs/PRIVATE.md   |   Concepts: docs/CONCEPTS.md   |   GUI help: docs/DASHBOARD.md"
