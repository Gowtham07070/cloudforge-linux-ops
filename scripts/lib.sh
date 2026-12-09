#!/usr/bin/env bash
# Shared helpers. Paths can be overridden with environment variables, which is
# also how the test-suite runs everything inside a temp directory.
APP_NAME="${APP_NAME:-cloudforge}"
BASE_DIR="${BASE_DIR:-/opt/${APP_NAME}}"
RELEASES_DIR="${RELEASES_DIR:-${BASE_DIR}/releases}"
CURRENT_LINK="${CURRENT_LINK:-${BASE_DIR}/current}"
KEEP_RELEASES="${KEEP_RELEASES:-5}"
HEALTH_URL="${HEALTH_URL:-http://127.0.0.1:3000/health}"
HEALTH_RETRIES="${HEALTH_RETRIES:-10}"
HEALTH_DELAY="${HEALTH_DELAY:-2}"
# Set RESTART_CMD="" to skip the service restart (used in tests)
RESTART_CMD="${RESTART_CMD-sudo systemctl restart ${APP_NAME}}"

log()  { printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${0##*/}" "$*"; }
die()  { log "ERROR: $*" >&2; exit 1; }

restart_service() {
  if [[ -n "${RESTART_CMD}" ]]; then
    log "Restarting service: ${RESTART_CMD}"
    eval "${RESTART_CMD}"
  else
    log "RESTART_CMD empty, skipping restart"
  fi
}

wait_for_health() {
  local i
  for ((i = 1; i <= HEALTH_RETRIES; i++)); do
    if curl -fsS --max-time 3 "${HEALTH_URL}" > /dev/null 2>&1; then
      log "Health check passed (attempt ${i})"
      return 0
    fi
    log "Health check failed (attempt ${i}/${HEALTH_RETRIES}), retrying in ${HEALTH_DELAY}s"
    sleep "${HEALTH_DELAY}"
  done
  return 1
}

# Atomically repoint the "current" symlink: create a temp link, then rename over the old one.
switch_release() {
  local target="$1"
  ln -sfn "${target}" "${CURRENT_LINK}.tmp"
  mv -Tf "${CURRENT_LINK}.tmp" "${CURRENT_LINK}"
}
