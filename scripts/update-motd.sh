#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# System Information Login Banner - Decisions at Scale
# Modernized from a legacy /etc/motd script.
# Writes a one-line summary to /etc/motd instead of recomputing
# it on every login.
#
# Usage: sudo ./update-motd.sh [--dry-run]
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

DRY_RUN=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        -h|--help) echo "Usage: $0 [--dry-run]"; exit 0 ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

# Every lookup has a fallback: hostnamectl needs systemd, and this script should
# still produce a banner in a container, a chroot, or a rescue shell.
HOSTNAME="$(hostnamectl --static 2>/dev/null || cat /etc/hostname 2>/dev/null || uname -n)"

CPU="$(lscpu 2>/dev/null | awk -F: '/Model name/ {gsub(/^[ \t]+/,"",$2); print $2; exit}')"
[ -n "$CPU" ] || CPU="$(awk -F: '/^model name/ {gsub(/^[ \t]+/,"",$2); print $2; exit}' \
    /proc/cpuinfo 2>/dev/null)"
[ -n "$CPU" ] || CPU="unknown CPU"

if command -v free >/dev/null 2>&1; then
    MEM_TOTAL="$(free -h | awk '/^Mem:/ {print $2}')"
    MEM_USED="$(free -h | awk '/^Mem:/ {print $3}')"
else
    MEM_TOTAL="unknown"
    MEM_USED="unknown"
fi

UPTIME="$(uptime -p 2>/dev/null | sed 's/^up //')"
[ -n "$UPTIME" ] || UPTIME="$(uptime 2>/dev/null | sed 's/.*up //; s/,.*//')"
[ -n "$UPTIME" ] || UPTIME="unknown"

USERS="$(who 2>/dev/null | wc -l)"

BANNER="$(printf '%s | %s | Memory %s used of %s | Up %s | %s users' \
    "$HOSTNAME" "$CPU" "$MEM_USED" "$MEM_TOTAL" "$UPTIME" "$USERS")"

if [ "$DRY_RUN" = true ]; then
    echo "[DRY RUN] Would write: $BANNER"
else
    printf '%s\n' "$BANNER" > /etc/motd
    echo "Wrote /etc/motd: $BANNER"
fi
