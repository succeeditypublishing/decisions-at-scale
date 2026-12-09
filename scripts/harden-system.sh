#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# System Hardening Baseline - Decisions at Scale
# Applies kernel hardening parameters from Chapter 7.
# Governance decisions implemented:
#   - Source-routed packets are not trusted (accept_source_route = 0)
#   - ICMP redirects are not accepted (accept_redirects = 0)
#   - Reverse-path filtering prevents IP spoofing (rp_filter = 1)
#   - SYN cookies prevent TCP SYN flood DoS (tcp_syncookies = 1)
#   - ASLR is enforced at maximum (randomize_va_space = 2)
#   - Core dumps from setuid binaries are disabled (suid_dumpable = 0)
#   - Kernel module loading is disabled post-boot, only with
#     --allow-module-lockdown (a one-way door until reboot)
#
# Usage: ./harden-system.sh [--dry-run]
# Target: AlmaLinux 8/9/10, Rocky 8/9/10, RHEL 8/9/10, CentOS Stream 9/10
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y procps-ng" >&2
    exit 3
}
need sysctl

DRY_RUN=false
ALLOW_LOCKDOWN=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --allow-module-lockdown) ALLOW_LOCKDOWN=true; shift ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

# Distribution detection
if [ -f /etc/os-release ]; then
    # shellcheck source=/dev/null
. /etc/os-release
    DISTRO="$ID"
    VERSION="$VERSION_ID"
else
    echo "ERROR: Cannot detect distribution. /etc/os-release not found."
    exit 1
fi

case "$DISTRO" in
    almalinux|rocky|rhel|centos|ol) ;;
    *)
        echo "ERROR: this script targets the RHEL family (AlmaLinux, Rocky, RHEL, CentOS Stream)." >&2
        echo "       Detected: $DISTRO $VERSION" >&2
        exit 3 ;;
esac

SYSCTL_CONF="/etc/sysctl.d/99-hardening.conf"
BACKUP="${SYSCTL_CONF}.bak.$(date +%Y%m%d%H%M%S)"

log() { echo "[$(date '+%H:%M:%S')] $1"; }
verify_param() {
    local param="$1" expected="$2"
    local actual
    actual=$(sysctl -n "$param" 2>/dev/null || echo "unknown")
    if [ "$actual" != "$expected" ]; then
        log "WARNING: $param = $actual (expected $expected)"
        return 1
    fi
}

log "System Hardening Baseline - Decisions at Scale"
log "Distribution: $DISTRO $VERSION"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN (no changes)' || echo 'LIVE')"
echo ""

# Backup existing configuration
if [ "$DRY_RUN" = false ] && [ -f "$SYSCTL_CONF" ]; then
    cp "$SYSCTL_CONF" "$BACKUP"
    log "Backup saved to $BACKUP"
fi

# Write configuration
if [ "$DRY_RUN" = false ]; then
    cat > "$SYSCTL_CONF" << 'SYSCTL_EOF'
net.ipv4.conf.all.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.log_martians = 1
kernel.randomize_va_space = 2
fs.suid_dumpable = 0
SYSCTL_EOF
    if [ "$ALLOW_LOCKDOWN" = true ]; then
        # Deliberately a separate file, applied last: once this lands, no new
        # module can load until the host reboots. Anything still relying on a
        # module that is not loaded now will fail at the next driver request.
        printf 'kernel.modules_disabled = 1\n' > /etc/sysctl.d/99-modules-disabled.conf
    fi
    sysctl --system > /dev/null 2>&1
    log "Configuration written to $SYSCTL_CONF"
    if [ "$ALLOW_LOCKDOWN" = true ]; then
        log "WARNING: kernel module loading is now disabled. Reboot to clear it."
    fi
else
    log "[DRY RUN] Would write hardening parameters to $SYSCTL_CONF"
    cat "$SYSCTL_CONF" 2>/dev/null || echo "  (file does not exist yet)"
fi

# Verification
echo ""
if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Skipping verification - nothing was applied"
else
log "Verifying parameters..."
FAILS=0
verify_param net.ipv4.conf.all.accept_source_route 0 || ((FAILS+=1))
verify_param net.ipv4.conf.all.accept_redirects 0 || ((FAILS+=1))
verify_param net.ipv4.conf.all.rp_filter 1 || ((FAILS+=1))
verify_param net.ipv4.tcp_syncookies 1 || ((FAILS+=1))
verify_param kernel.randomize_va_space 2 || ((FAILS+=1))
if [ "$ALLOW_LOCKDOWN" = true ]; then
    verify_param kernel.modules_disabled 1 || ((FAILS+=1))
fi

if [ $FAILS -eq 0 ]; then
    log "All parameters verified OK"
else
    log "WARNING: $FAILS parameter(s) not at expected values"
    exit 1
fi
fi

if [ "$DRY_RUN" = true ]; then
    log "DRY RUN complete - no changes applied"
fi
