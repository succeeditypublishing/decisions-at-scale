#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Access Control Audit - Decisions at Scale
# Finds world-writable files and directories from Chapter 20.
#
# Usage: ./audit-permissions.sh [--dry-run] [path1 path2 ...]
# Default path: /etc /var /home
# =============================================================================

set -eu
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y findutils" >&2
    exit 3
}
need find

DRY_RUN=false
ARGS=()

for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=true ;;
        -h|--help)
            echo "Usage: $0 [--dry-run] [path ...]"
            echo "Default paths: /etc /var /home. Exits 1 if anything world-writable is found."
            exit 0 ;;
        -*) echo "ERROR: unknown option: $arg" >&2; exit 2 ;;
        *) ARGS+=("$arg") ;;
    esac
done

if [ ${#ARGS[@]} -eq 0 ]; then
    PATHS=(/etc /var /home)
else
    PATHS=("${ARGS[@]}")
fi

log() { echo "[$(date '+%H:%M:%S')] $1"; }

log "Access Control Audit - Decisions at Scale"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"
log "Scanning: ${PATHS[*]}"
[ "$DRY_RUN" = true ] && log "Note: this audit only reads the filesystem; dry-run and live produce the same report."
echo ""

find "${PATHS[@]}" -type f -perm -002 -ls 2>/dev/null | while read -r line; do
    echo "WORLD-WRITABLE FILE: $line"
done

find "${PATHS[@]}" -type d -perm -002 -ls 2>/dev/null | while read -r line; do
    echo "WORLD-WRITABLE DIR:  $line"
done

FILE_COUNT=$(find "${PATHS[@]}" -type f -perm -002 2>/dev/null | wc -l)
DIR_COUNT=$(find "${PATHS[@]}" -type d -perm -002 2>/dev/null | wc -l)

echo ""
log "Results: $FILE_COUNT world-writable files, $DIR_COUNT world-writable directories"

if [ "$FILE_COUNT" -gt 0 ] || [ "$DIR_COUNT" -gt 0 ]; then
    log "ACTION REQUIRED: Review each finding. Document exceptions or fix."
    exit 1
else
    log "Clean - no world-writable items found."
fi
