#!/bin/bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================================
# Server Bootstrap and Hardening - Decisions at Scale
# Modernized from a legacy CentOS install script.
# Governance decisions implemented:
#   - SELinux stays enforcing (never disabled)
#   - SSH rejects root and password auth; keys only
#   - Default-deny nftables ruleset, not iptables
#   - Automatic security updates via dnf-automatic
#   - AIDE initialized for file integrity monitoring
#
# The administrator account and key are created BEFORE sshd is hardened, so
# a bad key or a missing group cannot lock you out of the host.
#
# Usage: sudo ./bootstrap-server.sh [--dry-run]
# Target: AlmaLinux 9/10, Rocky 9/10, RHEL 9/10, CentOS Stream 9/10
#         (RHEL family only. Other distributions are refused with a clear message.)
# =============================================================================

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

DRY_RUN=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        -h|--help)
            echo "Usage: $0 [--dry-run]"
            echo "Creates an admin user from your public key, then hardens SSH,"
            echo "installs a default-deny firewall, enables automatic updates and"
            echo "initialises AIDE. Run it from the console, not over SSH."
            exit 0 ;;
        *) echo "ERROR: unknown option: $1" >&2; exit 2 ;;
    esac
done

log() { echo "[$(date '+%H:%M:%S')] $1"; }
run() {
    if [ "$DRY_RUN" = true ]; then
        log "[DRY RUN] $*"
    else
        log "RUN: $*"
        "$@"
    fi
}

if [ "$DRY_RUN" = false ] && [ "$(id -u)" -ne 0 ]; then
    log "ERROR: run as root"
    exit 1
fi

# --- Distribution guard ------------------------------------------------------
if [ ! -r /etc/os-release ]; then
    log "ERROR: /etc/os-release not found - unsupported system"
    exit 3
fi
# shellcheck source=/dev/null
. /etc/os-release

case "${ID:-}${ID_LIKE:-}" in
    *almalinux*|*rocky*|*rhel*|*centos*|*ol*|*fedora*) ;;
    *)
        log "ERROR: this script targets the RHEL family only (AlmaLinux, Rocky, RHEL, CentOS Stream)."
        log "       Detected: ${PRETTY_NAME:-unknown}."
        log "       Use an AlmaLinux, Rocky, RHEL or CentOS Stream host."
        exit 3 ;;
esac

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed. Install it with:" >&2
    echo "       sudo dnf install -y ${2:-$1}" >&2
    exit 3
}

need dnf dnf
need sshd openssh-server
need systemctl systemd
need nft nftables

log "Server Bootstrap - Decisions at Scale"
log "Distribution: ${PRETTY_NAME:-$ID}"
log "Mode: $([ "$DRY_RUN" = true ] && echo 'DRY RUN' || echo 'LIVE')"

# --- Base packages and update ----------------------------------------------
run dnf install -y epel-release
run dnf install -y vim lsof wget chrony aide nftables
run dnf -y upgrade

# --- SELinux: leave mandatory access control on ----------------------------
if [ "$DRY_RUN" = false ]; then
    setenforce 1 || log "WARNING: setenforce failed - is SELinux built in?"
    if grep -q '^SELINUX=' /etc/selinux/config 2>/dev/null; then
        sed -i 's/^SELINUX=.*/SELINUX=enforcing/' /etc/selinux/config
    else
        printf '%s\n' 'SELINUX=enforcing' >> /etc/selinux/config 2>/dev/null || true
    fi
else
    log "[DRY RUN] Would set SELinux to enforcing"
fi

# --- Time and SSH service ---------------------------------------------------
run systemctl enable --now chronyd
run systemctl enable --now sshd

# --- Administrator account (created before sshd changes) --------------------
MARK_BEGIN="# BEGIN decisions-at-scale hardening"
MARK_END="# END decisions-at-scale hardening"
SSHD_CONF=/etc/ssh/sshd_config

if [ "$DRY_RUN" = false ]; then
    read -r -p "Administrator username: " ADMIN_USER
    [ -n "$ADMIN_USER" ] || { log "ERROR: username required"; exit 11; }

    read -r -p "Administrator SSH public key: " ADMIN_KEY
    case "$ADMIN_KEY" in
        ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*\ *) ;;
        *) log "ERROR: that is not a usable SSH public key - nothing changed"; exit 12 ;;
    esac

    getent group sshusers >/dev/null || groupadd sshusers
    id -u "$ADMIN_USER" >/dev/null 2>&1 || useradd -m "$ADMIN_USER"
    usermod -a -G wheel "$ADMIN_USER"
    usermod -a -G sshusers "$ADMIN_USER"

    install -d -m 700 -o "$ADMIN_USER" -g "$ADMIN_USER" "/home/$ADMIN_USER/.ssh"
    printf '%s\n' "$ADMIN_KEY" > "/home/$ADMIN_USER/.ssh/authorized_keys"
    chmod 600 "/home/$ADMIN_USER/.ssh/authorized_keys"
    chown "$ADMIN_USER:$ADMIN_USER" "/home/$ADMIN_USER/.ssh/authorized_keys"
    log "Administrator $ADMIN_USER created and added to wheel,sshusers"
else
    log "[DRY RUN] Would create the administrator user from a supplied public key"
fi

# --- SSH hardening (validated on a copy before it is installed) ------------
if [ "$DRY_RUN" = false ]; then
    SSHD_TMP=$(mktemp)
    cp "$SSHD_CONF" "$SSHD_TMP"
    SSHD_BACKUP="${SSHD_CONF}.pre-decisions-at-scale"
    if [ ! -f "$SSHD_BACKUP" ]; then
        cp -p "$SSHD_CONF" "$SSHD_BACKUP"
        log "Original SSH config saved to $SSHD_BACKUP"
    fi

    if grep -qF "$MARK_BEGIN" "$SSHD_CONF"; then
        log "SSH hardening block already present - leaving it in place"
    else
        # Put the block first: sshd uses the first value it reads, and the
        # shipped sshd_config includes drop-ins at the top.
        {
            printf '%s\n' "$MARK_BEGIN"
            printf '%s\n' "PermitRootLogin no"
            printf '%s\n' "PasswordAuthentication no"
            printf '%s\n' "PubkeyAuthentication yes"
            printf '%s\n' "AllowGroups sshusers"
            printf '%s\n' "MaxAuthTries 3"
            printf '%s\n' "LoginGraceTime 30"
            printf '%s\n' "$MARK_END"
            cat "$SSHD_CONF"
        } > "$SSHD_TMP"
    fi

    if sshd -t -f "$SSHD_TMP"; then
        install -m 600 "$SSHD_TMP" "$SSHD_CONF"
        systemctl reload sshd
        log "sshd config validated and installed"
    else
        log "ERROR: sshd config test failed - $SSHD_CONF left unchanged"
        rm -f "$SSHD_TMP"
        exit 10
    fi
    rm -f "$SSHD_TMP"
else
    log "[DRY RUN] Would validate and install the SSH hardening block"
fi

# --- nftables default-deny --------------------------------------------------
NFT_TMP=$(mktemp)
cat > "$NFT_TMP" << 'NFT'
flush ruleset

table inet filter {
    chain input {
        type filter hook input priority 0; policy drop;
        iif lo accept
        ct state established,related accept
        ip protocol icmp limit rate 5/second accept
        ip6 nexthdr ipv6-icmp limit rate 5/second accept
        tcp dport 22 accept
        log prefix "bootstrap-input-drop: " limit rate 10/minute
    }
    chain forward {
        type filter hook forward priority 0; policy drop;
        ct state established,related accept
    }
    chain output {
        type filter hook output priority 0; policy accept;
    }
}
NFT

if [ "$DRY_RUN" = false ]; then
    if systemctl is-active --quiet firewalld; then
        log "WARNING: firewalld is active; disabling it so nftables owns the ruleset"
        systemctl disable --now firewalld || log "WARNING: could not disable firewalld"
    fi
    install -m 644 "$NFT_TMP" /etc/nftables.conf
    nft -f /etc/nftables.conf
    systemctl enable --now nftables
    log "nftables ruleset installed at /etc/nftables.conf and loaded"
else
    log "[DRY RUN] Would install /etc/nftables.conf and load it"
fi
rm -f "$NFT_TMP"

# --- Automatic security updates --------------------------------------------
# Package and timer names differ between dnf4 (AlmaLinux 8 and 9) and dnf5
# releases: dnf-automatic.timer versus dnf5-plugin-automatic with
# dnf5-automatic.timer. Install whichever the release offers and enable
# whichever timer exists, instead of assuming one name and failing halfway.
if [ "$DRY_RUN" = true ]; then
    log "[DRY RUN] Would install the automatic-update package this release provides"
    log "[DRY RUN] Would set apply_updates = yes and enable its systemd timer"
else
    if dnf install -y dnf-automatic >/dev/null 2>&1; then
        log "Automatic updates: dnf-automatic installed"
    elif dnf install -y dnf5-plugin-automatic >/dev/null 2>&1; then
        log "Automatic updates: dnf5-plugin-automatic installed"
    else
        log "WARNING: neither dnf-automatic nor dnf5-plugin-automatic is available on this release"
    fi

    if [ -f /etc/dnf/automatic.conf ]; then
        if grep -q '^apply_updates' /etc/dnf/automatic.conf; then
            sed -i 's/^apply_updates.*/apply_updates = yes/' /etc/dnf/automatic.conf
        else
            log "WARNING: apply_updates missing from /etc/dnf/automatic.conf - set it manually"
        fi
    fi

    AUTO_TIMER=""
    for t in dnf-automatic.timer dnf5-automatic.timer dnf-automatic-install.timer; do
        if systemctl list-unit-files "$t" 2>/dev/null | grep -q "^$t"; then
            AUTO_TIMER="$t"
            break
        fi
    done
    if [ -n "$AUTO_TIMER" ]; then
        systemctl enable --now "$AUTO_TIMER" && log "Automatic updates enabled via $AUTO_TIMER"
    else
        log "WARNING: no automatic-update timer found - check the package install before relying on it"
    fi
fi

# --- File integrity monitoring ---------------------------------------------
run aide --init
if [ "$DRY_RUN" = false ] && [ -f /var/lib/aide/aide.db.new.gz ]; then
    mv /var/lib/aide/aide.db.new.gz /var/lib/aide/aide.db.gz
    log "AIDE baseline installed"
fi

if [ "$DRY_RUN" = true ]; then
    log "DRY RUN - no changes applied."
fi
log "Bootstrap complete. Open a second session as the new user before closing this one."
