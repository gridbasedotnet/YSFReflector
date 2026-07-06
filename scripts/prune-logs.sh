#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# ============================================================================
#  prune-logs.sh — delete self-rotated daily logs older than N days.
#  Only needed when FileRotate=1 (the program's own daily rotation), because
#  those dated files accumulate forever. Default: keep 30 days.
#     sudo DAYS=14 ./scripts/prune-logs.sh
# ============================================================================
set -euo pipefail
LOG_DIR=/var/log/YSFReflector
DAYS=${DAYS:-30}
find "$LOG_DIR" -maxdepth 1 -type f -name 'YSFReflector-*.log' -mtime "+$DAYS" -print -delete
echo "pruned logs older than $DAYS days in $LOG_DIR"
