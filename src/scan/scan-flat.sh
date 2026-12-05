#!/usr/bin/env bash
# Explicitly guarded flatbed scan. Default behavior is refusal/skip.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
umask 027

DEVICE=${SCAN_DEVICE:-}
OUTPUT=${SCAN_OUTPUT:-}
TIMEOUT=${SCAN_TIMEOUT:-}
CONFIRM=0

usage() {
    cat <<'USAGE'
Usage: scan-flat.sh --confirm [--device SANE_DEVICE] [--output FILE]

Refuses unless --confirm is supplied and AUTO_SCAN_TEST=1. This can move the
flatbed scanner; run it only as an explicit operator-authorized test.
Environment: SCAN_DEVICE, SCAN_OUTPUT, SCAN_TIMEOUT (1-300 seconds).
USAGE
}

while (($#)); do
    case "$1" in
        --confirm) CONFIRM=1; shift ;;
        --device) (($# >= 2)) || { usage >&2; exit 64; }; DEVICE=$2; shift 2 ;;
        --output) (($# >= 2)) || { usage >&2; exit 64; }; OUTPUT=$2; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 64 ;;
    esac
done

load_config || { printf 'STATUS=FAIL\nNOTE=Invalid configuration; no scan was started.\n'; exit 78; }
auto_scan=$AUTO_SCAN_TEST

if (( ! CONFIRM )) || [[ "$auto_scan" != 1 ]]; then
    printf 'STATUS=SKIPPED\n'
    printf 'NOTE=Requires --confirm and AUTO_SCAN_TEST=1; no scan was started.\n'
    exit 0
fi
if ! command -v scanimage >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\nNOTE=scanimage is unavailable; no scan was started.\n'
    exit 2
fi
case "$TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be numeric; no scan was started.\n'; exit 64 ;;
esac
if ((TIMEOUT < 1 || TIMEOUT > 300)); then
    printf 'STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be between 1 and 300 seconds; no scan was started.\n'
    exit 64
fi
command -v timeout >/dev/null 2>&1 || { printf 'STATUS=FAIL\nNOTE=timeout is required for bounded scanning; no scan was started.\n'; exit 69; }
[[ -n "$DEVICE" ]] || { printf 'STATUS=FAIL\nNOTE=A SANE device must be supplied explicitly; no scan was started.\n'; exit 64; }
if [[ -z "$OUTPUT" ]]; then
    OUTPUT=$(mktemp "${TMPDIR:-/tmp}/onecloud-flat.XXXXXX.png")
fi
options=$(timeout "$TIMEOUT" scanimage -d "$DEVICE" --help 2>&1) || { printf 'STATUS=FAIL\nNOTE=Cannot query SANE device options; no scan was started.\n'; exit 1; }
if grep -Eqi -- '--source[[:space:]]+Flatbed([[:space:]]|$)|Flatbed.*\[.*\]' <<<"$options"; then
    source_form=--source=Flatbed
elif grep -Eqi -- '--scan-source[[:space:]]+Flatbed([[:space:]]|$)|scan-source.*Flatbed' <<<"$options"; then
    source_form=--scan-source=Flatbed
else
    printf 'STATUS=FAIL\nNOTE=Cannot confirm Flatbed source option; no scan was started.\n'
    exit 1
fi
args=(scanimage -d "$DEVICE" "$source_form" --format=png --output-file="$OUTPUT")
timeout "$TIMEOUT" "${args[@]}"

printf 'STATUS=DETECTED\nOUTPUT=%s\n' "$OUTPUT"
printf 'SCOPE=flatbed only; ADF remains NOT_TESTED\n'
