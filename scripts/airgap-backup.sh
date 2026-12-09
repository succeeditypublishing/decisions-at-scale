#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Air Gap Backup Orchestrator - Decisions at Scale
# Coordinates backup windows from Chapter 36.
# Governance decisions:
#   - Backup targets unreachable outside scheduled windows
#   - Primary and secondary windows do not overlap
#   - Client certificate authentication only - no passwords
#   - Verification runs before the window closes
#
# Usage: ./airgap-backup.sh [--dry-run] [--secondary]
# Cron (production cluster):
#   0 1 * * * /usr/local/sbin/airgap-backup.sh
#   0 4 * * * /usr/local/sbin/airgap-backup.sh --secondary
# Cron (backup servers):
#   0 1 * * * /usr/local/sbin/backup-window-open.sh
#   30 3 * * * /usr/local/sbin/backup-window-close.sh
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y proxmox-backup-client (Proxmox repository) iputils" >&2
    exit 3
}
need proxmox-backup-client
need ping

DRY_RUN=false
SECONDARY=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --secondary) SECONDARY=true; shift ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

# No default addresses. Pointing a backup at an address you did not choose is
# worse than failing, so both hosts are required explicitly.
PRIMARY_HOST="${PBS_PRIMARY:-}"
SECONDARY_HOST="${PBS_SECONDARY:-}"
PBS_FINGERPRINT="${PBS_FINGERPRINT:-}"
KEYFILE="${PBS_KEYFILE:-/etc/pbs/backup-key.enc}"
DATASTORE="${PBS_DATASTORE:-daily}"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"; }

if [ "$SECONDARY" = true ]; then
    [ -n "$SECONDARY_HOST" ] || [ "$DRY_RUN" = true ] || { echo "ERROR: set PBS_SECONDARY to the secondary backup server address" >&2; exit 2; }
    TARGET="$SECONDARY_HOST"
    WINDOW="secondary (04:00-06:30)"
else
    [ -n "$PRIMARY_HOST" ] || [ "$DRY_RUN" = true ] || { echo "ERROR: set PBS_PRIMARY to the primary backup server address" >&2; exit 2; }
    TARGET="$PRIMARY_HOST"
    WINDOW="primary (01:00-03:30)"
fi

log "Air Gap Backup Orchestrator - Decisions at Scale"
log "Window: $WINDOW | Target: ${TARGET:-<unset>}"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would connect to ${TARGET:-<unset>} and run backup"
    exit 0
fi

[ ! -f "$KEYFILE" ] && { log "ERROR: Keyfile not found: $KEYFILE"; exit 2; }

log "Waiting for backup target..."
for i in $(seq 1 12); do
    if ping -c 1 -W 2 "$TARGET" > /dev/null 2>&1; then
        log "Target reachable"
        break
    fi
    [ "$i" -eq 12 ] && { log "ERROR: Target unreachable"; exit 3; }
    sleep 5
done

log "Starting backup..."
if BACKUP_OUT=$(proxmox-backup-client backup "root.pxar:/" \
    --repository "${TARGET}:${DATASTORE}" \
    ${PBS_FINGERPRINT:+--fingerprint "$PBS_FINGERPRINT"} \
    --keyfile "$KEYFILE" 2>&1); then
    printf '%s\n' "$BACKUP_OUT" | tail -3
    SNAPSHOT=$(printf '%s\n' "$BACKUP_OUT" | sed -n 's/^Starting backup: *//p' | head -1)
    if [ -n "$SNAPSHOT" ]; then
        log "Verifying snapshot $SNAPSHOT (index restore test)..."
        if proxmox-backup-client restore "$SNAPSHOT" index.json.blob - \
            --repository "${TARGET}:${DATASTORE}" \
            ${PBS_FINGERPRINT:+--fingerprint "$PBS_FINGERPRINT"} \
            --keyfile "$KEYFILE" > /dev/null 2>&1; then
            log "Integrity verified for $SNAPSHOT"
        else
            log "ERROR: integrity check failed for $SNAPSHOT"
            exit 5
        fi
    else
        log "WARNING: could not determine snapshot name - list snapshots manually"
    fi
else
    log "ERROR: Backup failed"
    printf '%s\n' "$BACKUP_OUT" | tail -5
    exit 4
fi

log "Backup window complete"
