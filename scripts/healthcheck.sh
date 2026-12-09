#!/usr/bin/env bash
# Cron-friendly health check. Exit 0 = up, 1 = down. Appends a timestamped line to the log.
set -uo pipefail
source "$(dirname "$0")/lib.sh"
LOG_FILE="${LOG_FILE:-/var/log/${APP_NAME}-health.log}"

if curl -fsS --max-time 5 "${HEALTH_URL}" > /dev/null 2>&1; then
  echo "$(date '+%F %T') UP"   >> "${LOG_FILE}"; exit 0
else
  echo "$(date '+%F %T') DOWN" >> "${LOG_FILE}"; exit 1
fi
