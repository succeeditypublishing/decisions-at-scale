#!/usr/bin/env bash
# Educational sample - not production-ready. Do not run directly in production.
# Review and test first on a disposable supported RHEL-family VM; see TESTING.md.
# =============================================================
# Image Scan - Decisions at Scale, Chapter 37
#
# Scans a container image with Trivy and fails the build when
# the image carries HIGH or CRITICAL vulnerabilities that have
# a fix available. That distinction matters: an unfixable CVE in
# a base image is a decision to record, a fixable one is work
# you have not done yet.
#
# Requires: trivy (https://trivy.dev), bash 4+.
#
# Usage: ./image-scan.sh IMAGE[:TAG|@sha256:...] [--dry-run]
#        [--severity HIGH,CRITICAL] [--include-unfixed]
#
# Exit codes: 0 pass, 1 findings at or above the threshold,
#             2 usage error, 3 dependency missing.
# =============================================================

set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "ERROR: '$1' is not installed." >&2
    echo "       Install with the official script:" >&2
    echo "       curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin" >&2
    exit 3
}

IMAGE=""
DRY_RUN=false
SEVERITY="HIGH,CRITICAL"
IGNORE_UNFIXED=true

for arg in "$@"; do
    case "$arg" in
        --dry-run)        DRY_RUN=true ;;
        --ignore-unfixed) IGNORE_UNFIXED=true ;;
        --include-unfixed) IGNORE_UNFIXED=false ;;
        --severity=*)     SEVERITY="${arg#*=}" ;;
        -h|--help)        sed -n '2,22p' "$0"; exit 0 ;;
        -*)               echo "error: unknown option: $arg" >&2; exit 2 ;;
        *)                if [ -z "$IMAGE" ]; then IMAGE="$arg"; else echo "error: one image at a time" >&2; exit 2; fi ;;
    esac
done

[ -n "$IMAGE" ] || { echo "usage: $0 IMAGE[:TAG] [--dry-run] [--severity HIGH,CRITICAL] [--include-unfixed]" >&2; exit 2; }

if [ "$DRY_RUN" = false ]; then
    need trivy
fi

CMD=(trivy image --quiet --severity "$SEVERITY" --exit-code 1 --no-progress)
if [ "$IGNORE_UNFIXED" = true ]; then
    CMD+=(--ignore-unfixed)
fi
CMD+=("$IMAGE")

echo "Image scan"
echo "  image:    $IMAGE"
echo "  severity: $SEVERITY"
echo "  command:  ${CMD[*]}"

if [ "$DRY_RUN" = true ]; then
    echo ""
    echo "DRY RUN - nothing scanned. Remove --dry-run to run it."
    exit 0
fi

echo ""
"${CMD[@]}"
rc=$?

case "$rc" in
    0) echo ""
       echo "Result: no $SEVERITY findings with a fix available."
       echo "Read the full report anyway before you ship it."
       exit 0 ;;
    1) echo ""
       echo "Result: findings at $SEVERITY. Patch the base image and rebuild."
       echo "Do not patch inside the running container."
       exit 1 ;;
    *) echo ""
       echo "Result: trivy failed with exit $rc. A scanner that cannot run is a failed scan, not a clean one." >&2
       exit 1 ;;
esac
