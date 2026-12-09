#!/usr/bin/env bash
# Usage: rollback.sh [release-id]
# With no argument, rolls back to the release deployed just before the current one.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

CURRENT="$(readlink -f "${CURRENT_LINK}" 2>/dev/null || true)"
[[ -n "${CURRENT}" ]] || die "No current release"

if [[ -n "${1:-}" ]]; then
  TARGET="${RELEASES_DIR}/$1"
else
  TARGET="$(ls -1d "${RELEASES_DIR}"/*/ | sed 's#/$##' | sort | grep -B1 -x "${CURRENT}" | head -n1 || true)"
  [[ "${TARGET}" != "${CURRENT}" ]] || die "No older release available"
fi
[[ -d "${TARGET}" ]] || die "Release not found: ${TARGET}"

log "Rolling back ${CURRENT} -> ${TARGET}"
switch_release "${TARGET}"
restart_service
wait_for_health || die "Service unhealthy after rollback"
log "Rollback complete"
