#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# shellcheck shell=bash disable=SC1091
# =============================================================================
# Verify the companion scripts on this host - Decisions at Scale
#
# Runs every script in dry-run mode, records the exit code, and writes a
# report you can paste into a ticket or send with a bug report.
#
# Nothing here changes the system: mutating scripts run with --dry-run, and
# the read-only checks run as-is.
#
# Usage:  ./verify-on-alma.sh
# Output: verify-report.txt in the current directory
# =============================================================================

set -u
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

REPORT="verify-report.txt"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

{
    echo "Decisions at Scale - script verification"
    echo "date:     $(date -Is)"
    echo "host:     $(hostname)"
    echo "kernel:   $(uname -r)"
    if [ -r /etc/os-release ]; then
        . /etc/os-release
        echo "os:       ${PRETTY_NAME:-unknown} (ID=${ID:-?} VERSION_ID=${VERSION_ID:-?})"
    fi
    echo "dnf:      $(command -v dnf || echo missing)"
    echo "systemd:  $(command -v systemctl || echo missing)"
    echo "nft:      $(command -v nft || echo missing)"
    printf 'selinux:  %s\n' "$(command -v getenforce >/dev/null 2>&1 && getenforce 2>/dev/null || echo missing)"
    echo
} > "$REPORT"

if ! grep -qiE '^(ID=)(almalinux|rocky|rhel|centos)' /etc/os-release 2>/dev/null; then
    echo "WARNING: this does not look like a RHEL-family release." | tee -a "$REPORT"
    echo "         The scripts refuse to run on other distributions by design." | tee -a "$REPORT"
    echo | tee -a "$REPORT"
fi

printf '%-32s %-4s %s\n' "script" "rc" "result" | tee -a "$REPORT"

run_case() {
    local name="$1"; shift
    local out rc
    out="$("$@" 2>&1)"; rc=$?
    local verdict
    case "$rc" in
        0) verdict="OK - ran clean" ;;
        1) verdict="OK - ran, found items to review" ;;
        2) verdict="OK - usage/argument error" ;;
        3) verdict="SKIP - dependency or platform missing" ;;
        *) verdict="FAIL - unexpected error" ;;
    esac
    printf '%-32s %-4s %s\n' "$name" "$rc" "$verdict" | tee -a "$REPORT"
    if [ "$rc" -gt 3 ]; then
        echo "    --- output ---" | tee -a "$REPORT"
        printf '%s\n' "$out" | tail -5 | sed 's/^/    /' | tee -a "$REPORT"
    fi
}

echo '{"name":"verify","tools":[{"name":"read_file","scope":"fs:read"}],"limits":{"max_tool_calls":10,"timeout_seconds":30},"logging":{"audit":true}}' > "$TMP/manifest.json"
printf 'token: ghp_exampleexampleexampleexample1234\n' > "$TMP/sample.txt"

run_case harden-system.sh            bash ./harden-system.sh --dry-run
run_case audit-permissions.sh        bash ./audit-permissions.sh --dry-run
run_case bootstrap-server.sh         bash ./bootstrap-server.sh --dry-run
run_case migration-preflight.sh      bash ./migration-preflight.sh --dry-run
run_case observability-baseline.sh   bash ./observability-baseline.sh --dry-run
run_case verify-backups.sh           bash ./verify-backups.sh --dry-run
run_case airgap-backup.sh            bash ./airgap-backup.sh --dry-run
run_case wireguard-keygen.sh         bash ./wireguard-keygen.sh --dry-run
run_case backup-window-open.sh       bash ./backup-window-open.sh --dry-run
run_case backup-window-close.sh      bash ./backup-window-close.sh --dry-run
run_case update-motd.sh              bash ./update-motd.sh --dry-run
run_case image-scan.sh               bash ./image-scan.sh alpine:3.20 --dry-run
run_case agent-tool-policy-check.sh  bash ./agent-tool-policy-check.sh "$TMP/manifest.json"
run_case ai-context-redactor.sh      bash ./ai-context-redactor.sh "$TMP/sample.txt"
run_case ai-prompt-injection-probe.sh bash ./ai-prompt-injection-probe.sh --dry-run
run_case nftables-baseline.conf      sh -c 'command -v nft >/dev/null || exit 3; nft -c -f ./nftables-baseline.conf'

{
    echo
    echo "How to read this:"
    echo "  0  ran clean"
    echo "  1  ran and reported findings (normal for audit and policy scripts)"
    echo "  2  refused because arguments were missing (usage message)"
    echo "  3  refused because a dependency or the platform is missing"
    echo "  >3 unexpected error: copy that block into a bug report"
    echo
    echo "A 3 on a dependency line is not a script bug. Install the package it"
    echo "names and run again. On AlmaLinux 9 the usual missing pieces are"
    echo "proxmox-backup-client, wireguard-tools and trivy."
} | tee -a "$REPORT"

chmod +x verify-on-alma.sh 2>/dev/null || true
