#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Air Gap Backup Window - Close
# Disables the network interface after backup completion.
# Governance decision: the interface must return to DOWN state
# regardless of whether the backup succeeded. A failed backup
# does not justify leaving the interface exposed.
#
# Usage: ./backup-window-close.sh [--dry-run]
# Cron:  30 3 * * * /usr/local/sbin/backup-window-close.sh
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y iproute" >&2
    exit 3
}
need ip

DRY_RUN=false
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true
# Required, with no default. On a Proxmox host the obvious name is often the
# management bridge, and taking that down closes the window on yourself.
INTERFACE="${BACKUP_INTERFACE:-}"
if [ -z "$INTERFACE" ]; then
    [ "$DRY_RUN" = true ] || { echo "ERROR: set BACKUP_INTERFACE to the NIC used for the backup window" >&2; exit 2; }
    INTERFACE="<interface>"
fi

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"; }

log "Air Gap Window - CLOSE"
log "Interface: $INTERFACE | Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would disable $INTERFACE"
    exit 0
fi

ip link set "${INTERFACE}" down

if ip link show "${INTERFACE}" | grep -q "state DOWN"; then
    log "Interface $INTERFACE is DOWN - air gap restored"
else
    log "ERROR: Interface $INTERFACE failed to go down"
    exit 1
fi
