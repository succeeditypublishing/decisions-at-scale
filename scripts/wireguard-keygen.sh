#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# WireGuard Key Generator - Decisions at Scale
# Generates keypair from Chapter 9 with strict umask.
#
# Usage: ./wireguard-keygen.sh [--dry-run] [--peer NAME]
#        WG_DIR overrides the output directory (default /etc/wireguard).
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y wireguard-tools" >&2
    exit 3
}
need wg

DRY_RUN=false
PEER_NAME=""
FORCE=false
WG_DIR="${WG_DIR:-/etc/wireguard}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --force) FORCE=true; shift ;;
        --peer)
            [[ $# -ge 2 && -n "$2" ]] || { echo "ERROR: --peer needs a name" >&2; exit 2; }
            PEER_NAME="$2"; shift 2 ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

if [ -n "$PEER_NAME" ]; then
    case "$PEER_NAME" in
        */*|*..*|*[!A-Za-z0-9._-]*)
            echo "ERROR: peer name may contain only letters, digits, dot, underscore and hyphen" >&2
            exit 2 ;;
    esac
fi

log() { echo "[$(date '+%H:%M:%S')] $1"; }

log "WireGuard Key Generator - Decisions at Scale"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would generate keys in $WG_DIR/"
    exit 0
fi

command -v wg >/dev/null 2>&1 || { echo "ERROR: wg not found (install wireguard-tools)" >&2; exit 3; }

umask 077
mkdir -p "$WG_DIR"

if [ -n "$PEER_NAME" ]; then
    TARGET="${WG_DIR}/${PEER_NAME}.key"
else
    TARGET="${WG_DIR}/private.key"
fi
if [ "$FORCE" = false ] && [ -e "$TARGET" ]; then
    echo "ERROR: $TARGET already exists; use --force to overwrite it" >&2
    exit 1
fi

PRIVATE_KEY=$(wg genkey)
PUBLIC_KEY=$(echo "$PRIVATE_KEY" | wg pubkey)

if [ -n "$PEER_NAME" ]; then
    KEYFILE="${WG_DIR}/${PEER_NAME}.key"
    echo "$PRIVATE_KEY" > "$KEYFILE"
    chmod 600 "$KEYFILE"
    log "Keys generated for peer: $PEER_NAME"
    log "Private key: $KEYFILE (0600)"
    log "Public key:  $PUBLIC_KEY"
else
    echo "$PRIVATE_KEY" > "$WG_DIR/private.key"
    echo "$PUBLIC_KEY" > "$WG_DIR/public.key"
    chmod 600 "$WG_DIR/private.key" "$WG_DIR/public.key"
    log "Keys generated in $WG_DIR/"
    log "Public key: $PUBLIC_KEY"
fi
