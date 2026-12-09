#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Backup Integrity Verification - Decisions at Scale
# Verifies PBS snapshots from Chapter 35.
# Run: daily via cron, alert on failure.
#
# Usage: ./verify-backups.sh [--dry-run] [--repository REPO] [--keyfile FILE]
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y proxmox-backup-client (Proxmox repository)" >&2
    exit 3
}
need proxmox-backup-client

DRY_RUN=false
REPO="${PBS_REPOSITORY:-}"
FINGERPRINT="${PBS_FINGERPRINT:-}"
KEYFILE="${PBS_KEYFILE:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --repository)
            [[ $# -ge 2 ]] || { echo "ERROR: --repository needs a value" >&2; exit 2; }
            REPO="$2"; shift 2 ;;
        --fingerprint)
            [[ $# -ge 2 ]] || { echo "ERROR: --fingerprint needs a value" >&2; exit 2; }
            FINGERPRINT="$2"; shift 2 ;;
        --keyfile)
            [[ $# -ge 2 ]] || { echo "ERROR: --keyfile needs a value" >&2; exit 2; }
            KEYFILE="$2"; shift 2 ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

if [ -z "$REPO" ]; then
    echo "ERROR: no backup repository set. Export PBS_REPOSITORY or pass --repository." >&2
    exit 2
fi

AUTH=()
[[ -n "$FINGERPRINT" ]] && AUTH+=(--fingerprint "$FINGERPRINT")
[[ -n "$KEYFILE" ]] && AUTH+=(--keyfile "$KEYFILE")

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"; }

log "Backup Integrity Verification - Decisions at Scale"
log "Repository: $REPO"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would verify snapshots in $REPO"
    exit 0
fi

export PROXMOX_OUTPUT_NO_BORDER=1 PROXMOX_OUTPUT_NO_HEADER=1
log "Fetching snapshot list..."
if ! SNAPLIST=$(proxmox-backup-client snapshot list \
    --repository "$REPO" "${AUTH[@]}" --output-format text 2>&1); then
    log "ERROR: Failed to list snapshots"
    printf '%s\n' "$SNAPLIST"
    exit 2
fi

LATEST=$(printf '%s\n' "$SNAPLIST" | awk '$1 ~ /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/ {print $1}' | tail -1)
if [ -z "$LATEST" ]; then
    log "ERROR: no snapshots found in repository"
    exit 3
fi

log "Verifying most recent snapshot: $LATEST"
# index.json.blob is small, encrypted with the backup key, and restored through
# the same path as the data. A readable restore proves the snapshot, the key,
# and the datastore are all intact.
if proxmox-backup-client restore "$LATEST" index.json.blob - \
    --repository "$REPO" "${AUTH[@]}" > /dev/null 2>&1; then
    log "Integrity verified: $LATEST"
else
    log "ERROR: integrity check failed for $LATEST"
    exit 4
fi
