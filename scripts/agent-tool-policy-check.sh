#!/usr/bin/env bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================
# Agent Tool Policy Check
# Decisions at Scale, Chapter 29
#
# Reads an agent tool manifest and fails on the permissions
# that turn a manipulated model into an incident: unrestricted
# shell, broad filesystem access, open egress, unapproved
# destructive actions, secrets in the environment, missing
# audit logging, and no execution limits.
#
# Requires: bash 4+, jq.
#
# Usage: ./agent-tool-policy-check.sh MANIFEST.json [--verbose]
#
# Manifest shape:
# {
#   "agent": "support-triage",
#   "tools": [
#     {"name": "shell", "type": "shell",
#      "command_allowlist": ["uptime"]},
#     {"name": "kb", "type": "filesystem",
#      "paths": ["/srv/kb"], "read_only": true},
#     {"name": "api", "type": "http",
#      "egress_allowlist": ["api.example.com"]}
#   ],
#   "secrets": {"in_environment": false},
#   "logging": {"audit": true, "tool_calls": true},
#   "limits": {"max_tokens": 4096, "timeout_seconds": 60,
#              "max_tool_calls": 20}
# }
#
# Exit codes: 0 pass (warnings allowed), 1 policy finding,
#             2 usage error.
# =============================================================

set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# --- dependency preflight: refuse to start rather than fail halfway ----------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install it with: sudo dnf install -y jq" >&2
    exit 3
}
need jq

VERBOSE=false
MANIFEST=""

for arg in "$@"; do
    case "$arg" in
        --verbose) VERBOSE=true ;;
        --dry-run) echo "Note: this checker only reads the manifest; --dry-run has no effect." ;;
        -h|--help) sed -n '2,34p' "$0"; exit 0 ;;
        -*) echo "error: unknown option: $arg" >&2; exit 2 ;;
        *) if [ -z "$MANIFEST" ]; then
               MANIFEST="$arg"
           else
               echo "error: one manifest at a time" >&2
               exit 2
           fi ;;
    esac
done

[ -n "$MANIFEST" ] || { echo "usage: $0 MANIFEST.json" >&2; exit 2; }
[ -f "$MANIFEST" ] || { echo "error: no such manifest: $MANIFEST" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "error: jq not found" >&2; exit 2; }
jq -e . "$MANIFEST" >/dev/null 2>&1 || {
    echo "error: $MANIFEST is not valid JSON" >&2
    exit 2
}

FAILS=0
WARNS=0

fail() { printf '[FAIL] %-42s %s\n' "$1" "${2:-}"; FAILS=$((FAILS + 1)); }
warn() { printf '[WARN] %-42s %s\n' "$1" "${2:-}"; WARNS=$((WARNS + 1)); }

# tool_rule LABEL JQ_FILTER - JQ_FILTER must emit offending tool names.
tool_rule() {
    local label="$1" filter="$2" hits
    [ "$VERBOSE" = true ] && printf '  .. %s\n' "$label"
    hits="$(jq -r "(.tools // [])[] | $filter | .name // \"<unnamed>\"" "$MANIFEST" 2>/dev/null)"
    [ -n "$hits" ] || return 0
    while IFS= read -r name; do
        [ -n "$name" ] && fail "$label" "tool=$name"
    done <<< "$hits"
}

echo "Agent tool policy check"
echo "Manifest: $MANIFEST"
echo "Agent:    $(jq -r '.agent // "<unnamed>"' "$MANIFEST")"
echo "Tools:    $(jq -r '(.tools // []) | length' "$MANIFEST")"
echo ""

tool_rule "shell tool without command allowlist" \
    'select(.type=="shell") | select(((.command_allowlist // []) | length) == 0)'
tool_rule "shell wildcard allowlist" \
    'select(.type=="shell") | select((.command_allowlist // []) | any(. == "*"))'
tool_rule "filesystem tool rooted at / or *" \
    'select((.paths // []) | any(. == "/" or . == "*" or . == "/**"))'
tool_rule "filesystem write without approval" \
    'select(.type=="filesystem") | select((.read_only // false) == false) | select((.approval_required // false) == false)'
tool_rule "http tool without egress allowlist" \
    'select(.type=="http") | select(((.egress_allowlist // []) | length) == 0)'
tool_rule "http wildcard egress" \
    'select((.egress_allowlist // []) | any(. == "*"))'
tool_rule "wildcard scope" \
    'select((.scopes // []) | any(. == "*"))'
tool_rule "destructive scope without approval" \
    'select((.scopes // []) | any(. == "write" or . == "delete" or . == "admin" or . == "deploy")) | select((.approval_required // false) == false)'

# Whole-manifest controls.
[ "$VERBOSE" = true ] && printf '  .. %s\n' "manifest-level controls"
if [ "$(jq -r '.secrets.in_environment // false' "$MANIFEST")" = "true" ]; then
    fail "secrets exposed in environment" "move them behind the broker"
fi
if [ "$(jq -r '((.logging.audit // false) or (.logging.tool_calls // false))' "$MANIFEST")" != "true" ]; then
    fail "audit logging not enabled" "no evidence after an incident"
fi
if [ "$(jq -r '.limits.max_tool_calls // empty' "$MANIFEST")" = "" ]; then
    fail "no max_tool_calls limit" "an agent loop becomes an outage"
fi
if [ "$(jq -r '.limits.timeout_seconds // empty' "$MANIFEST")" = "" ]; then
    warn "no timeout_seconds limit" "long requests hold resources"
fi
if [ "$(jq -r '.limits.max_tokens // empty' "$MANIFEST")" = "" ]; then
    warn "no max_tokens limit" "cost is unbounded"
fi
if [ "$(jq -r '(.tools // []) | length' "$MANIFEST")" -gt 20 ]; then
    warn "more than 20 tools exposed" "review the surface deliberately"
fi
if [ "$(jq -r '(.tools // []) | length' "$MANIFEST")" -eq 0 ]; then
    warn "manifest declares no tools" "check this is the intended profile"
fi

[ "$((FAILS + WARNS))" -gt 0 ] && echo ""
if [ "$FAILS" -gt 0 ]; then
    echo "Result: $FAILS policy finding(s), $WARNS warning(s)." \
         "Do not promote this agent."
    exit 1
fi
echo "Result: policy pass, $WARNS warning(s). Re-check after every tool change."
