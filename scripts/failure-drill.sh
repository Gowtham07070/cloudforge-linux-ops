#!/usr/bin/env bash
# Failure drill: deliberately stop CloudForge, measure how long monitoring takes to notice,
# restore it, and measure time to recovery. Prints numbers you can paste into an incident report
# (docs/INCIDENT-REPORT-TEMPLATE.md).
#
# Needs the monitoring stack running (monitoring/docker-compose.yml) and sudo rights for systemctl.
# Run it on a test machine, never on a system real users depend on.
set -euo pipefail

PROM_URL="${PROM_URL:-http://127.0.0.1:9090}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:3000/health}"
ALERT_NAME="${ALERT_NAME:-CloudForgeDown}"
STOP_CMD="${STOP_CMD:-sudo systemctl stop cloudforge}"
START_CMD="${START_CMD:-sudo systemctl start cloudforge}"
DETECT_TIMEOUT="${DETECT_TIMEOUT:-300}"
RECOVER_TIMEOUT="${RECOVER_TIMEOUT:-120}"
POLL_INTERVAL="${POLL_INTERVAL:-5}"

log() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }
die() { log "ERROR: $*" >&2; exit 1; }

alert_firing() {
  curl -fsS --max-time 5 "${PROM_URL}/api/v1/alerts" 2> /dev/null \
    | python3 -c 'import json, sys
alerts = json.load(sys.stdin)["data"]["alerts"]
sys.exit(0 if any(a["labels"].get("alertname") == sys.argv[1] and a["state"] == "firing" for a in alerts) else 1)' "${ALERT_NAME}"
}

app_healthy() { curl -fsS --max-time 3 "${HEALTH_URL}" > /dev/null 2>&1; }

app_healthy || die "App is not healthy before the drill starts; fix that first"

log "STEP 1: stopping the application (simulated outage)"
T_FAIL=${SECONDS}
eval "${STOP_CMD}"
app_healthy && die "App still answers after stop command"

log "STEP 2: waiting for alert ${ALERT_NAME} to fire (timeout ${DETECT_TIMEOUT}s)"
detected=0
while ((SECONDS - T_FAIL < DETECT_TIMEOUT)); do
  if alert_firing; then
    detected=1
    break
  fi
  sleep "${POLL_INTERVAL}"
done
T_DETECT=$((SECONDS - T_FAIL))

if ((detected == 1)); then
  log "Alert fired after ${T_DETECT}s"
else
  log "WARNING: alert did not fire within ${DETECT_TIMEOUT}s"
fi

log "STEP 3: restoring the application"
T_RESTORE_START=${SECONDS}
eval "${START_CMD}"
recovered=0
while ((SECONDS - T_RESTORE_START < RECOVER_TIMEOUT)); do
  if app_healthy; then
    recovered=1
    break
  fi
  sleep 1
done
T_RECOVER=$((SECONDS - T_FAIL))

echo
echo "================ DRILL RESULT ================"
if ((detected == 1)); then echo "Time to detect (outage -> alert firing): ${T_DETECT}s"; else echo "Time to detect: NOT DETECTED"; fi
if ((recovered == 1)); then echo "Time to recover (outage -> healthy):     ${T_RECOVER}s"; else echo "Time to recover: NOT RECOVERED, investigate"; fi
echo "=============================================="

((detected == 1 && recovered == 1))
