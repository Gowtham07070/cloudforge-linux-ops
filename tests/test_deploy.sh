#!/usr/bin/env bash
# End-to-end test of deploy, rollback, auto-rollback and backup, run in a temp dir.
# Uses a tiny fake "app" (python http.server) so no Node or systemd is needed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
export PORT=$((20000 + RANDOM % 10000))
export PIDFILE="${TMP}/server.pid"
stop_server() {
  if [[ -f "${PIDFILE}" ]]; then kill "$(cat "${PIDFILE}")" 2>/dev/null || true; rm -f "${PIDFILE}"; fi
}
trap 'stop_server; rm -rf "${TMP}"' EXIT

export BASE_DIR="${TMP}/app" BACKUP_DIR="${TMP}/backups" CONFIG_DIR="${TMP}/etc"
export HEALTH_URL="http://127.0.0.1:${PORT}/health" HEALTH_RETRIES=3 HEALTH_DELAY=1
export SKIP_NPM=1 KEEP_RELEASES=2 LOG_FILE="${TMP}/health.log"
mkdir -p "${CONFIG_DIR}" && echo "PORT=3000" > "${CONFIG_DIR}/app.env"

pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; exit 1; }

# "restart" = (re)start a fake server serving the current release dir; /health exists only if the
# release contains a file called "health"
export RESTART_CMD="restart_fake"
restart_fake() {
  if [[ -f "${PIDFILE}" ]]; then kill "$(cat "${PIDFILE}")" 2>/dev/null || true; rm -f "${PIDFILE}"; sleep 0.3; fi
  ( cd "${BASE_DIR}/current" && exec python3 -m http.server "${PORT}" --bind 127.0.0.1 >/dev/null 2>&1 ) &
  echo $! > "${PIDFILE}"
  sleep 0.7
}
export -f restart_fake

make_release() { # $1 = name, $2 = healthy? (yes/no)
  local d="${TMP}/src-$1"; mkdir -p "${d}"
  echo "$1" > "${d}/VERSION"
  [[ "$2" == "yes" ]] && echo ok > "${d}/health"
  tar -czf "${TMP}/$1.tar.gz" -C "${d}" .
}

make_release v1 yes; make_release v2 yes; make_release v3 yes; make_release bad no

# 1. first deploy
"${ROOT}/scripts/deploy.sh" "${TMP}/v1.tar.gz" >/dev/null
[[ "$(cat "${BASE_DIR}/current/VERSION")" == "v1" ]] && pass "first deploy serves v1" || fail "first deploy"
sleep 1

# 2. second deploy
"${ROOT}/scripts/deploy.sh" "${TMP}/v2.tar.gz" >/dev/null
[[ "$(cat "${BASE_DIR}/current/VERSION")" == "v2" ]] && pass "second deploy serves v2" || fail "second deploy"
sleep 1

# 3. manual rollback
"${ROOT}/scripts/rollback.sh" >/dev/null
[[ "$(cat "${BASE_DIR}/current/VERSION")" == "v1" ]] && pass "manual rollback returns to v1" || fail "manual rollback"
"${ROOT}/scripts/deploy.sh" "${TMP}/v2.tar.gz" >/dev/null; sleep 1

# 4. unhealthy release triggers automatic rollback
if "${ROOT}/scripts/deploy.sh" "${TMP}/bad.tar.gz" >/dev/null 2>&1; then fail "bad release should exit non-zero"; fi
[[ "$(cat "${BASE_DIR}/current/VERSION")" == "v2" ]] && pass "bad release auto-rolled back to v2" || fail "auto rollback"

# 5. retention keeps at most KEEP_RELEASES
sleep 1; "${ROOT}/scripts/deploy.sh" "${TMP}/v3.tar.gz" >/dev/null
COUNT="$(ls -1 "${BASE_DIR}/releases" | wc -l)"
[[ "${COUNT}" -le 2 ]] && pass "retention kept ${COUNT} releases" || fail "retention (${COUNT} releases)"

# 6. backup creates a verified archive
"${ROOT}/scripts/backup.sh" >/dev/null
ls "${BACKUP_DIR}"/*.tar.gz >/dev/null 2>&1 && ls "${BACKUP_DIR}"/*.sha256 >/dev/null 2>&1 \
  && pass "backup archive and checksum created" || fail "backup"

# 7. healthcheck script reports UP
"${ROOT}/scripts/healthcheck.sh" && grep -q UP "${LOG_FILE}" && pass "healthcheck logs UP" || fail "healthcheck"
echo "ALL TESTS PASSED"
