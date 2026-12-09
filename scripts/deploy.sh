#!/usr/bin/env bash
# Usage: deploy.sh <path-to-release-tarball.tar.gz>
# Extracts a new timestamped release, installs production dependencies, switches the
# "current" symlink atomically, restarts the service and verifies health.
# If the health check fails, it rolls back to the previous release automatically.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ARCHIVE="${1:-}"
[[ -f "${ARCHIVE}" ]] || die "Usage: $0 <release.tar.gz>"

RELEASE_ID="$(date +%Y%m%d%H%M%S)"
RELEASE_PATH="${RELEASES_DIR}/${RELEASE_ID}"

mkdir -p "${RELEASES_DIR}"
PREVIOUS="$(readlink -f "${CURRENT_LINK}" 2>/dev/null || true)"

log "Extracting ${ARCHIVE} to ${RELEASE_PATH}"
mkdir -p "${RELEASE_PATH}"
tar -xzf "${ARCHIVE}" -C "${RELEASE_PATH}"

if [[ -f "${RELEASE_PATH}/package-lock.json" && "${SKIP_NPM:-0}" != "1" ]]; then
  log "Installing production dependencies"
  (cd "${RELEASE_PATH}" && npm ci --omit=dev)
fi

log "Switching ${CURRENT_LINK} -> ${RELEASE_PATH}"
switch_release "${RELEASE_PATH}"
restart_service

if wait_for_health; then
  log "Deploy ${RELEASE_ID} succeeded"
else
  log "Deploy ${RELEASE_ID} FAILED health check"
  if [[ -n "${PREVIOUS}" && -d "${PREVIOUS}" ]]; then
    log "Rolling back to ${PREVIOUS}"
    switch_release "${PREVIOUS}"
    restart_service
    wait_for_health && log "Rollback succeeded" || log "Rollback ALSO unhealthy, manual action needed"
  else
    log "No previous release to roll back to"
  fi
  rm -rf "${RELEASE_PATH}"
  exit 1
fi

# Retention: keep the newest N releases (never delete the active one).
# Sort by release ID (a timestamp), not mtime: tar restores the archive's own timestamps.
ACTIVE="$(readlink -f "${CURRENT_LINK}")"
mapfile -t OLD < <(ls -1d "${RELEASES_DIR}"/*/ 2>/dev/null | sed 's#/$##' | sort -r | tail -n +$((KEEP_RELEASES + 1)))
for dir in "${OLD[@]:-}"; do
  [[ -n "${dir}" && "$(readlink -f "${dir}")" != "${ACTIVE}" ]] && { log "Pruning ${dir}"; rm -rf "${dir}"; }
done
exit 0
