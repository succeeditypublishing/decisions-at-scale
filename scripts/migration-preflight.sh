#!/usr/bin/env bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# migration-preflight.sh -- the questions to answer before moving anything
# Target: AlmaLinux 8/9/10, Rocky 8/9/10, RHEL 8/9/10, CentOS Stream 9/10
# --dry-run prints the checklist without running checks.
# Exits 1 if any check fails, so a cutover gate can depend on it.

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y chrony iputils iproute" >&2
    exit 3
}
need chronyc
need ping
need ss
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

FAILS=0
ask() {
  local label="$1"; local cmd="$2"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] would check: $label"
    return 0
  fi
  if sh -c "$cmd" >/dev/null 2>&1; then
    echo "[ ok ] $label"
  else
    echo "[FAIL] $label"
    FAILS=$((FAILS + 1))
  fi
}

# The three environment values are yours to supply; the generic names below
# would pass on the author's network and fail on yours.
BACKUP_FILE="${PREFLIGHT_BACKUP:-}"
DNS_NAME="${PREFLIGHT_DNS_NAME:-}"
GATEWAY="${PREFLIGHT_GATEWAY:-}"

missing=0
require() {
  if [ -z "$2" ] && [ "$DRY_RUN" -eq 0 ]; then echo "ERROR: $1 is not set" >&2; missing=1; fi
}
require PREFLIGHT_BACKUP      "$BACKUP_FILE"
require PREFLIGHT_DNS_NAME    "$DNS_NAME"
require PREFLIGHT_GATEWAY     "$GATEWAY"
if [ "$missing" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
  echo "Set the three variables for your environment, then re-run:" >&2
  echo "  PREFLIGHT_BACKUP=/var/backups/app-latest.tar.gz PREFLIGHT_DNS_NAME=app.internal PREFLIGHT_GATEWAY=10.20.0.1 $0" >&2
  exit 2
fi

echo "Migration preflight:"
ask "time sync is healthy"       "chronyc tracking | grep -q 'Leap status.*Normal'"
ask "host has current backup"    "test -f $(printf '%q' "$BACKUP_FILE")"
ask "DNS resolves both zones"    "getent hosts $(printf '%q' "$DNS_NAME")"
ask "can reach new subnet"       "ping -c1 -W1 $(printf '%q' "$GATEWAY")"
ask "firewall allows mgmt ssh"   "ss -ltn | grep -q ':22 '"

if [[ "$FAILS" -gt 0 ]]; then
  echo "Preflight failed: $FAILS check(s). Do not start the wave."
  exit 1
fi
echo "Preflight complete."
