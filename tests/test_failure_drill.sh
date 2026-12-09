#!/usr/bin/env bash
# Tests scripts/failure-drill.sh with a stubbed curl that behaves like Prometheus and the app.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
mkdir -p "${TMP}/bin"

# State files: "stopped" exists while the app is down; alert-after = polls before the alert fires
cat > "${TMP}/bin/curl" <<'STUB'
#!/usr/bin/env bash
url="${*: -1}"
case "${url}" in
  */health)
    [[ -f "${STUB_DIR}/stopped" ]] && exit 22
    echo '{"status":"ok"}' ;;
  */api/v1/alerts)
    n=$(( $(cat "${STUB_DIR}/polls" 2>/dev/null || echo 0) + 1 )); echo "${n}" > "${STUB_DIR}/polls"
    if [[ -f "${STUB_DIR}/decoy" ]]; then
      echo '{"status":"success","data":{"alerts":[{"labels":{"alertname":"CloudForgeDown"},"state":"pending"},{"labels":{"alertname":"HighCPU"},"state":"firing"}]}}'
    elif [[ -f "${STUB_DIR}/never" || "${n}" -lt 3 ]]; then
      echo '{"status":"success","data":{"alerts":[]}}'
    else
      echo '{"status":"success","data":{"alerts":[{"labels":{"alertname":"CloudForgeDown","severity":"critical"},"state":"firing","value":"0"}]}}'
    fi ;;
  *) exit 22 ;;
esac
STUB
chmod +x "${TMP}/bin/curl"
export PATH="${TMP}/bin:${PATH}" STUB_DIR="${TMP}"
export STOP_CMD="touch ${TMP}/stopped" START_CMD="rm -f ${TMP}/stopped"
export POLL_INTERVAL=1 DETECT_TIMEOUT=6 RECOVER_TIMEOUT=3

failures=0
check() { if [[ "$2" == "$3" ]]; then echo "PASS: $1"; else echo "FAIL: $1 (expected $3, got $2)"; failures=$((failures + 1)); fi; }

rm -f "${TMP}/polls" "${TMP}/never" "${TMP}/stopped"
"${ROOT}/scripts/failure-drill.sh" > "${TMP}/out.log" 2>&1; check "drill passes when alert fires and app recovers" "$?" "0"
grep -q "Time to detect (outage -> alert firing)" "${TMP}/out.log"; check "result prints time to detect" "$?" "0"
grep -q "Time to recover" "${TMP}/out.log"; check "result prints time to recover" "$?" "0"

rm -f "${TMP}/polls" "${TMP}/stopped"; touch "${TMP}/never"
"${ROOT}/scripts/failure-drill.sh" > "${TMP}/out.log" 2>&1; check "drill fails when the alert never fires" "$?" "1"
grep -q "NOT DETECTED" "${TMP}/out.log"; check "missing alert is reported" "$?" "0"

rm -f "${TMP}/polls" "${TMP}/never" "${TMP}/stopped"; touch "${TMP}/decoy"
"${ROOT}/scripts/failure-drill.sh" > "${TMP}/out.log" 2>&1; check "pending alert plus a different firing alert is not detection" "$?" "1"
rm -f "${TMP}/decoy"

rm -f "${TMP}/polls" "${TMP}/never"; touch "${TMP}/stopped"
"${ROOT}/scripts/failure-drill.sh" > "${TMP}/out.log" 2>&1; check "drill refuses to start when app is already down" "$?" "1"

[[ ${failures} -eq 0 ]] && echo "ALL TESTS PASSED" || { echo "${failures} failed"; exit 1; }
