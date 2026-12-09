#!/usr/bin/env bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# observability-baseline.sh -- verify the monitoring essentials are live
# Target: AlmaLinux 8/9/10, Rocky 8/9/10, RHEL 8/9/10, CentOS Stream 9/10
# Units checked use the RHEL-family names only: chronyd, node_exporter, auditd, rsyslog.
# --dry-run prints what would be checked without changing anything.
# Exits 1 if any check fails.

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y systemd chrony" >&2
    exit 3
}
need systemctl
need chronyc
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

FAILS=0
check() {
  local name="$1"; shift
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] would check: $name"
    return 0
  fi
  if "$@" >/dev/null 2>&1; then
    echo "[ ok ] $name"
  else
    echo "[FAIL] $name"
    FAILS=$((FAILS + 1))
  fi
}

echo "Observability baseline:"
check "time daemon active"     systemctl is-active chronyd
check "NTP is synchronized"    sh -c 'chronyc tracking | grep -q "Leap status.*Normal"'
check "metrics agent active"   systemctl is-active node_exporter
check "auditd is active"       systemctl is-active auditd
check "log shipper active"     systemctl is-active rsyslog

if [[ "$FAILS" -gt 0 ]]; then
  echo "Baseline failed: $FAILS check(s)."
  exit 1
fi
echo "Done."
