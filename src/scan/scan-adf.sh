#!/usr/bin/env bash
# Explicitly guarded ADF scan. Default behavior is refusal/skip.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
umask 027

DEVICE=${SCAN_DEVICE:-}
OUTPUT_DIR=${SCAN_OUTPUT_DIR:-}
TIMEOUT=${SCAN_TIMEOUT:-}
CONFIRM=0

usage() {
    cat <<'USAGE'
Usage: scan-adf.sh --confirm [--device SANE_DEVICE] [--output-dir DIR]

Refuses unless --confirm is supplied and AUTO_ADF_TEST=1. This can feed paper;
run it only as an explicit operator-authorized test with paper loaded.
Environment: SCAN_DEVICE, SCAN_OUTPUT_DIR, SCAN_TIMEOUT (1-600 seconds).
USAGE
}

while (($#)); do
    case "$1" in
        --confirm) CONFIRM=1; shift ;;
        --device) (($# >= 2)) || { usage >&2; exit 64; }; DEVICE=$2; shift 2 ;;
        --output-dir) (($# >= 2)) || { usage >&2; exit 64; }; OUTPUT_DIR=$2; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage >&2; exit 64 ;;
    esac
done

load_config || { printf 'STATUS=FAIL\nNOTE=Invalid configuration; no ADF scan was started.\n'; exit 78; }
auto_adf=$AUTO_ADF_TEST

if (( ! CONFIRM )) || [[ "$auto_adf" != 1 ]]; then
    printf 'STATUS=SKIPPED\n'
    printf 'NOTE=Requires --confirm and AUTO_ADF_TEST=1; no ADF feed or scan was started.\n'
    exit 0
fi
if ! command -v scanimage >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\nNOTE=scanimage is unavailable; no ADF feed or scan was started.\n'
    exit 2
fi
case "$TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be numeric; no ADF feed or scan was started.\n'; exit 64 ;;
esac
if ((TIMEOUT < 1 || TIMEOUT > 600)); then
    printf 'STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be between 1 and 600 seconds; no ADF feed or scan was started.\n'
    exit 64
fi
command -v timeout >/dev/null 2>&1 || { printf 'STATUS=FAIL\nNOTE=timeout is required for bounded scanning; no ADF scan was started.\n'; exit 69; }
[[ -n "$DEVICE" ]] || { printf 'STATUS=FAIL\nNOTE=A SANE device must be supplied explicitly; no ADF scan was started.\n'; exit 64; }
if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-adf.XXXXXX")
fi
mkdir -p -- "$OUTPUT_DIR"
options=$(timeout "$TIMEOUT" scanimage -d "$DEVICE" --help 2>&1) || { printf 'STATUS=FAIL\nNOTE=Cannot query SANE device options; no ADF scan was started.\n'; exit 1; }
if grep -Eqi -- '--source[[:space:]]+ADF([[:space:]]|$)|ADF.*\[.*\]' <<<"$options"; then
    source_form=--source=ADF
elif grep -Eqi -- '--scan-source[[:space:]]+ADF([[:space:]]|$)|scan-source.*ADF' <<<"$options"; then
    source_form=--scan-source=ADF
else
    printf 'STATUS=FAIL\nNOTE=Cannot confirm ADF source option; no ADF scan was started.\n'
    exit 1
fi
args=(scanimage -d "$DEVICE" "$source_form" --batch="$OUTPUT_DIR/page-%04d.png" --format=png)
timeout "$TIMEOUT" "${args[@]}"

printf 'STATUS=DETECTED\nOUTPUT_DIR=%s\n' "$OUTPUT_DIR"
printf 'SCOPE=ADF only; inspect page count, order, and completeness\n'
