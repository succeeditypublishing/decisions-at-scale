#!/usr/bin/env bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================
# AI Context Redactor
# Decisions at Scale, Chapters 24 and 29
#
# Screens content before it reaches a model. In scan mode it
# reports what it found without printing the secret. In redact
# mode it writes a sanitised copy that keeps the document's
# shape, so the model still sees structure but not values.
#
# Requires: bash 4+ and coreutils. No network access.
#
# Usage:
#   ./ai-context-redactor.sh [--redact] [--out DIR] PATH...
#
# Exit codes: 0 clean (or redaction written), 1 findings,
#             2 usage error.
# =============================================================

set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

MODE=scan
OUT_DIR="./redacted"
DRY_RUN=false
TARGETS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --redact) MODE=redact ;;
        --dry-run) DRY_RUN=true ;;
        --out)
            [ -n "${2:-}" ] || { echo "error: --out needs a directory" >&2; exit 2; }
            OUT_DIR="$2"; shift ;;
        -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
        -*) echo "error: unknown option: $1" >&2; exit 2 ;;
        *) TARGETS+=("$1") ;;
    esac
    shift
done

[ ${#TARGETS[@]} -gt 0 ] || {
    echo "usage: $0 [--redact] [--out DIR] PATH..." >&2
    exit 2
}
for t in "${TARGETS[@]}"; do
    [ -e "$t" ] || { echo "error: no such path: $t" >&2; exit 2; }
done

# label<TAB>extended-regex<TAB>flags   (flags: i = case-insensitive)
RULES="$(cat <<'EOF'
aws-access-key	AKIA[0-9A-Z]{16}	-
aws-secret-key	aws_secret_access_key["'\'']?[[:space:]]*[:=][[:space:]]*["'\'']?[A-Za-z0-9/+=]{40}	i
github-token	gh[pousr]_[A-Za-z0-9]{36,}	-
slack-token	xox[baprs]-[A-Za-z0-9-]{10,}	-
openai-key	sk-[A-Za-z0-9_-]{20,}	-
google-api-key	AIza[0-9A-Za-z_-]{35}	-
jwt	eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}	-
password-assignment	(password|passwd|pwd)["'\'']?[[:space:]]*[:=][[:space:]]*[^[:space:]"'\'']{6,}	i
connection-string	(postgres|postgresql|mysql|mongodb|redis|amqp)://[^[:space:]]+	i
email-address	[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}	-
EOF
)"

FINDINGS=0
SECRETS=0

# Collapse multi-line PEM blocks so their bodies never reach a model.
collapse_pem() {
    awk '
        /-----BEGIN [A-Z ]*PRIVATE KEY-----/ { inblk=1; n=0; print "[REDACTED:private-key-block]"; next }
        inblk && /-----END [A-Z ]*PRIVATE KEY-----/ { inblk=0; next }
        inblk { n++; next }
        { print }
    '
}

# Card numbers are matched only when the Luhn checksum passes; a bare
# 16-digit number is usually an order id, and flagging it wastes attention.
# Interval expressions like {13,19} are avoided because mawk needs
# -W re-interval for them. mode=scan prints line numbers, mode=redact
# rewrites matching numbers in place.
pan_filter() {
    awk -v mode="$1" '
        function luhn(s,   i, d, sum, alt) {
            sum = 0; alt = 0
            for (i = length(s); i >= 1; i--) {
                d = substr(s, i, 1) + 0
                if (alt) { d *= 2; if (d > 9) d -= 9 }
                sum += d; alt = !alt
            }
            return sum % 10 == 0
        }
        function looks_like_pan(d) {
            return length(d) >= 13 && length(d) <= 19 && luhn(d)
        }
        mode == "scan" {
            n = split($0, tok, /[^0-9 -]/)
            for (i = 1; i <= n; i++) {
                t = tok[i]; gsub(/^[ -]+/, "", t); gsub(/[ -]+$/, "", t)
                if (t == "") continue
                d = t; gsub(/[ -]/, "", d)
                if (looks_like_pan(d)) { print NR; next }
            }
            next
        }
        {
            rest = $0; out = ""
            while (match(rest, /[0-9][0-9 -]*[0-9]/)) {
                pre  = substr(rest, 1, RSTART - 1)
                cand = substr(rest, RSTART, RLENGTH)
                rest = substr(rest, RSTART + RLENGTH)
                d = cand; gsub(/[ -]/, "", d)
                if (looks_like_pan(d))
                    out = out pre "[REDACTED:payment-card-number]"
                else
                    out = out pre cand
            }
            print out rest
        }
    ' "$2"
}

mask() {
    local v="$1"
    if [ ${#v} -le 6 ]; then
        printf '***'
    else
        printf '%s*** (%d chars)' "${v:0:4}" "${#v}"
    fi
}

scan_file() {
    local f="$1" rel="$2"
    local out=()

    if grep -qI . "$f" 2>/dev/null; then :; else
        echo "[skip] $rel (binary)"
        return
    fi

    local begin_lines
    begin_lines="$(grep -nE -- '-----BEGIN [A-Z ]*PRIVATE KEY-----' "$f" 2>/dev/null | cut -d: -f1)"
    if [ -n "$begin_lines" ]; then
        while IFS= read -r ln; do
            FINDINGS=$((FINDINGS + 1)); SECRETS=$((SECRETS + 1))
            out+=("${ln}	private-key-block	")
        done <<< "$begin_lines"
    fi

    local label re flags gopts hits
    while IFS=$'\t' read -r label re flags; do
        [ -n "${label:-}" ] || continue
        gopts=(-E -n)
        case "${flags:-}" in *i*) gopts+=(-i) ;; esac
        hits="$(grep "${gopts[@]}" -- "$re" "$f" 2>/dev/null)"
        [ -n "$hits" ] || continue
        while IFS= read -r hit; do
            ln="${hit%%:*}"
            val="${hit#*:}"
            FINDINGS=$((FINDINGS + 1))
            case "$label" in
                email-address) ;;
                *) SECRETS=$((SECRETS + 1)) ;;
            esac
            out+=("${ln}	${label}	$(mask "$val")")
        done <<< "$hits"
    done <<< "$RULES"

    local pans
    pans="$(pan_filter scan "$f")"
    if [ -n "$pans" ]; then
        while IFS= read -r ln; do
            FINDINGS=$((FINDINGS + 1)); SECRETS=$((SECRETS + 1))
            out+=("${ln}	payment-card-number	***")
        done <<< "$pans"
    fi

    [ ${#out[@]} -gt 0 ] || return 0
    local sorted
    sorted="$(printf '%s\n' "${out[@]}" | sort -n -t"$(printf '\t')" -k1,1)"
    while IFS=$'\t' read -r ln label extra; do
        [ -n "${ln:-}" ] || continue
        printf '  %s:%s  %-22s %s\n' "$rel" "$ln" "$label" "$extra"
    done <<< "$sorted"
}

redact_file() {
    local f="$1" dest="$2"
    mkdir -p "$(dirname "$dest")"
    local tmp
    tmp="$(mktemp "${dest}.XXXXXX")" || {
        echo "error: cannot write next to $dest" >&2
        return 1
    }

    collapse_pem < "$f" > "$tmp" || { rm -f "$tmp"; return 1; }

    local label re flags smod esc
    while IFS=$'\t' read -r label re flags; do
        [ -n "${label:-}" ] || continue
        # GNU sed: case-insensitivity is the I modifier, not -i (that is
        # in-place editing, which would consume the file and emit nothing).
        smod="g"
        case "${flags:-}" in *i*) smod="gI" ;; esac
        # Escape the sed delimiter; several rules legitimately contain slashes.
        esc="${re//\//\\/}"
        if ! sed -E "s/${esc}/[REDACTED:${label}]/${smod}" "$tmp" > "${tmp}.pass"; then
            rm -f "$tmp" "${tmp}.pass"
            echo "error: redaction failed on $f" >&2
            return 1
        fi
        mv "${tmp}.pass" "$tmp"
    done <<< "$RULES"

    if ! pan_filter redact "$tmp" > "${tmp}.pass"; then
        rm -f "$tmp" "${tmp}.pass"
        echo "error: redaction failed on $f" >&2
        return 1
    fi
    mv "${tmp}.pass" "$tmp"

    chmod 600 "$tmp" 2>/dev/null || true
    mv "$tmp" "$dest"
}

if [ "$DRY_RUN" = true ] && [ "$MODE" = redact ]; then MODE=scan; fi
echo "AI context redactor"
echo "Mode:    ${MODE}"
echo "Targets: ${TARGETS[*]}"
if [ "$DRY_RUN" = true ]; then
    echo "Note:    scan mode only reads files; dry-run and live behave the same."
fi
echo ""

shopt -s nullglob

# rel is relative to the target itself, so an absolute input path does not
# create out/data/workspace/... in the output tree.
process_one() {
    local f="$1" rel="$2" dest
    if [ "$MODE" = scan ]; then
        scan_file "$f" "$rel"
    else
        dest="${OUT_DIR}/${rel}"
        if [ "$(cd "$(dirname "$f")" && pwd)/$(basename "$f")" = \
             "$(mkdir -p "$(dirname "$dest")" && cd "$(dirname "$dest")" && pwd)/$(basename "$dest")" ]; then
            echo "error: refusing to overwrite the input file: $rel" >&2
            exit 2
        fi
        redact_file "$f" "$dest" || exit 2
        echo "  wrote ${dest}"
    fi
}

for t in "${TARGETS[@]}"; do
    root="${t%/}"
    if [ -d "$t" ]; then
        while IFS= read -r -d '' f; do
            process_one "$f" "${f#"$root"/}"
        done < <(find "$t" -type f -size -10M -print0 2>/dev/null)
    else
        root="$(dirname "$t")"
        process_one "$t" "${t#"$root"/}"
    fi
done

echo ""
if [ "$MODE" = redact ]; then
    echo "Redacted copies written to ${OUT_DIR}. Re-scan them before sending:"
    echo "  $0 ${OUT_DIR}"
    exit 0
fi

echo "Findings: ${FINDINGS} (${SECRETS} credential-like," \
     "$((FINDINGS - SECRETS)) identifier-like)"
if [ "$FINDINGS" -gt 0 ]; then
    echo "Do not send this content to a model. Redact it first:"
    echo "  $0 --redact --out ./redacted ${TARGETS[*]}"
    exit 1
fi
echo "Clean - nothing credential-like found. Review the content anyway."
