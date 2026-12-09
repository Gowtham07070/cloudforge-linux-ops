#!/usr/bin/env bash
# Starts the alert logger, posts an Alertmanager-style payload, checks it was printed.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
PORT=$((30000 + RANDOM % 10000))
PORT="${PORT}" python3 "${ROOT}/monitoring/alert-logger.py" > "${TMP}/out.log" 2>&1 &
PID=$!
trap 'kill "${PID}" 2>/dev/null; rm -rf "${TMP}"' EXIT
for _ in $(seq 1 20); do curl -s "http://127.0.0.1:${PORT}/" > /dev/null 2>&1 && break; sleep 0.2; done
curl -s -X POST "http://127.0.0.1:${PORT}/" -H 'Content-Type: application/json' \
  -d '{"alerts":[{"status":"firing","labels":{"alertname":"CloudForgeDown","severity":"critical"},"annotations":{"summary":"down"}}]}' > /dev/null
sleep 0.5
if grep -q "\[FIRING\] CloudForgeDown severity=critical down" "${TMP}/out.log"; then echo "PASS: alert logger prints firing alerts"; else echo "FAIL: alert logger"; cat "${TMP}/out.log"; exit 1; fi
