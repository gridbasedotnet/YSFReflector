#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ============================================================================
#  uninstall.sh — remove the YSF reflector service.
#  By default it stops + removes the program and unit, but KEEPS your config,
#  logs, and the service user. Pass --purge to remove those too.
#
#  Honors YSF_USER (default mmdvm) and YSF_GROUP (default = YSF_USER), matching
#  install.sh, so a custom user/group is cleaned up on --purge.
# ============================================================================
set -euo pipefail

APP_DIR=/opt/ysf-reflector
CONF_DIR=/etc/ysf-reflector
LOG_DIR=/var/log/YSFReflector
UNIT=/etc/systemd/system/ysf-reflector.service
YSF_USER=${YSF_USER:-mmdvm}
YSF_GROUP=${YSF_GROUP:-$YSF_USER}
PURGE=0

[ "$(id -u)" -eq 0 ] || { echo "run as root (sudo ./uninstall.sh)" >&2; exit 1; }
[ "${1:-}" = "--purge" ] && PURGE=1

for svc in ysf-reflector-dashboard.service ysf-reflector.service; do
  systemctl stop    "$svc" 2>/dev/null || true
  systemctl disable "$svc" 2>/dev/null || true
done
rm -f "$UNIT" /etc/systemd/system/ysf-reflector-dashboard.service /etc/sudoers.d/ysf-reflector-dashboard
systemctl daemon-reload
rm -rf "$APP_DIR"
echo "removed reflector + dashboard services, sudoers rule, and $APP_DIR"

if [ "$PURGE" -eq 1 ]; then
  rm -rf "$CONF_DIR" "$LOG_DIR"
  getent passwd "$YSF_USER"  >/dev/null && userdel  "$YSF_USER"  2>/dev/null || true
  # Remove the group only if it still exists and no longer has members using it.
  getent group  "$YSF_GROUP" >/dev/null && groupdel "$YSF_GROUP" 2>/dev/null || true
  echo "purged config ($CONF_DIR), logs ($LOG_DIR), user $YSF_USER, group $YSF_GROUP"
else
  echo "kept config ($CONF_DIR) and logs ($LOG_DIR). Use --purge to remove them."
fi
