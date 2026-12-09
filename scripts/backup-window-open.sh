#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Air Gap Backup Window - Open
# Enables the network interface for the backup window.
# Runs locally on the backup server via cron at 01:00.
# Governance decision: the backup server exists on the network for
# exactly the duration of the backup window. Outside that window,
# the interface is physically down - no network path exists.
#
# Usage: ./backup-window-open.sh [--dry-run]
# Cron:  0 1 * * * /usr/local/sbin/backup-window-open.sh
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

log "Air Gap Window - OPEN"
log "Interface: $INTERFACE | Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would enable $INTERFACE"
    exit 0
fi

ip link set "${INTERFACE}" up
sleep 5

if ip addr show "${INTERFACE}" | grep -q "state UP"; then
    log "Interface $INTERFACE is UP - backup window open"
else
    log "ERROR: Interface $INTERFACE failed to come up"
    exit 1
fi
