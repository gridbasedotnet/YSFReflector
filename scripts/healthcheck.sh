#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ============================================================================
#  healthcheck.sh — is the reflector alive, listening, and who is linked?
# ============================================================================
set -euo pipefail

CONF=/etc/ysf-reflector/YSFReflector.ini
LOG_DIR=/var/log/YSFReflector
PORT=$(sed -n 's/^Port=\([0-9]\+\).*/\1/p' "$CONF" 2>/dev/null | head -1)
PORT=${PORT:-42000}

echo "== service =="
systemctl is-active ysf-reflector.service && systemctl --no-pager -l status ysf-reflector.service | sed -n '1,4p' || true

echo; echo "== UDP $PORT listener =="
if command -v ss >/dev/null; then ss -lunp 2>/dev/null | grep ":$PORT " || echo "  (nothing listening on UDP $PORT)"; fi

echo; echo "== today's log tail =="
today=$(date -u +%F)
f="$LOG_DIR/YSFReflector-$today.log"
if [ -f "$f" ]; then
  tail -n 12 "$f"
  echo; echo "== currently linked gateways =="
  grep 'Currently linked' "$f" | tail -1 || echo "  (none reported yet)"
else
  echo "  no log for $today at $f"
fi
