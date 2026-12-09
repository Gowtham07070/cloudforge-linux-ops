#!/usr/bin/env bash
# Creates a compressed, checksummed backup of configuration and the current release,
# then deletes backups older than RETENTION_DAYS.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

BACKUP_DIR="${BACKUP_DIR:-/var/backups/${APP_NAME}}"
CONFIG_DIR="${CONFIG_DIR:-/etc/${APP_NAME}}"
RETENTION_DAYS="${RETENTION_DAYS:-7}"
STAMP="$(date +%Y%m%d-%H%M%S)"
ARCHIVE="${BACKUP_DIR}/${APP_NAME}-${STAMP}.tar.gz"

mkdir -p "${BACKUP_DIR}"
SOURCES=()
[[ -d "${CONFIG_DIR}" ]] && SOURCES+=("${CONFIG_DIR}")
[[ -e "${CURRENT_LINK}" ]] && SOURCES+=("$(readlink -f "${CURRENT_LINK}")")
[[ ${#SOURCES[@]} -gt 0 ]] || die "Nothing to back up"

log "Creating ${ARCHIVE}"
tar -czf "${ARCHIVE}" "${SOURCES[@]}" 2>/dev/null
( cd "${BACKUP_DIR}" && sha256sum "$(basename "${ARCHIVE}")" > "$(basename "${ARCHIVE}").sha256" )

log "Verifying archive"
tar -tzf "${ARCHIVE}" > /dev/null
( cd "${BACKUP_DIR}" && sha256sum -c "$(basename "${ARCHIVE}").sha256" )

log "Deleting backups older than ${RETENTION_DAYS} days"
find "${BACKUP_DIR}" -name "${APP_NAME}-*.tar.gz*" -mtime "+${RETENTION_DAYS}" -print -delete
log "Backup complete"
