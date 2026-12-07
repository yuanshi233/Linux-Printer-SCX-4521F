#!/usr/bin/env bash
# Explicitly guarded flatbed scan. Default behavior is refusal/skip.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
# shellcheck source=src/scan/scan-common.sh
. "$SCRIPT_DIR/scan-common.sh"
umask 027

DEVICE=${SCAN_DEVICE:-}
OUTPUT=${SCAN_OUTPUT:-}
TIMEOUT=${SCAN_TIMEOUT:-}
CONFIRM=0
WORK_DIR=''
AUTO_OUTPUT_DIR=''
SCAN_SUCCEEDED=0

cleanup() {
    if (( ! SCAN_SUCCEEDED )) && [[ -n $AUTO_OUTPUT_DIR ]]; then
        rm -rf -- "$AUTO_OUTPUT_DIR" 2>/dev/null || true
    fi
    [[ -z $WORK_DIR ]] || rm -rf -- "$WORK_DIR" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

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
    printf 'STATUS=SKIPPED\nFLATBED_STATUS=SKIPPED\nADF_STATUS=NOT_TESTED\n'
    printf 'NOTE=Requires --confirm and AUTO_SCAN_TEST=1; no scan was started.\n'
    exit 0
fi
if ! command -v scanimage >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\nFLATBED_STATUS=NOT_TESTED\nADF_STATUS=NOT_TESTED\nNOTE=scanimage is unavailable; no scan was started.\n'
    exit 2
fi
case "$TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be numeric; no scan was started.\n'; exit 64 ;;
esac
if ! TIMEOUT=$(scan_decimal_in_range "$TIMEOUT" 300); then
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be between 1 and 300 seconds; no scan was started.\n'
    exit 64
fi
command -v timeout >/dev/null 2>&1 || { printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=timeout is required for bounded scanning; no scan was started.\n'; exit 69; }
[[ -n "$DEVICE" && "$DEVICE" != *$'\n'* ]] || { printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=A SANE device must be supplied explicitly; no scan was started.\n'; exit 64; }
[[ -z "$OUTPUT" || "$OUTPUT" != *$'\n'* ]] || { printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=Output path is invalid; no scan was started.\n'; exit 64; }

command -v python3 >/dev/null 2>&1 || {
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=python3 is required to validate PNG output; no scan was started.\n'
    exit 69
}
source_option=$(confirm_scan_source Flatbed) || {
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=%s; no scan was started.\n' "$source_option"
    exit 1
}

if [[ -z "$OUTPUT" ]]; then
    AUTO_OUTPUT_DIR=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-flat.XXXXXX") || {
        printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=Cannot create a private output directory; no scan was started.\n'
        exit 73
    }
    OUTPUT="$AUTO_OUTPUT_DIR/scan.png"
fi
if [[ -L "$OUTPUT" || ( -e "$OUTPUT" && ! -f "$OUTPUT" ) ]]; then
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=Refusing symlink or non-regular output target; no scan was started.\n'
    exit 64
fi
output_parent=$(dirname -- "$OUTPUT") && mkdir -p -- "$output_parent" || {
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=Cannot create the output directory; no scan was started.\n'
    exit 73
}
# Keep publication a rename even when TMPDIR is on a different filesystem.
WORK_DIR=$(mktemp -d -- "$output_parent/.onecloud-flat-work.XXXXXX") || {
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nNOTE=Cannot create a private staging directory; no scan was started.\n'
    exit 73
}
STAGED_OUTPUT="$WORK_DIR/output.png"

scan_rc=0
scanimage_bounded "--$source_option=Flatbed" --format=png --output-file="$STAGED_OUTPUT" || scan_rc=$?
if (( scan_rc != 0 )); then
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nSCAN_SOURCE=Flatbed\nNOTE=scanimage failed (exit %s); no output was accepted.\n' "$scan_rc"
    exit 1
fi
if ! validate_png "$STAGED_OUTPUT"; then
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nSCAN_SOURCE=Flatbed\nNOTE=scanimage returned success but output is missing, empty, truncated, or not PNG; no output was accepted.\n'
    exit 1
fi
mv -fT -- "$STAGED_OUTPUT" "$OUTPUT" || {
    printf 'STATUS=FAIL\nFLATBED_STATUS=FAIL\nSCAN_SOURCE=Flatbed\nNOTE=Validated scan output could not be stored.\n'
    exit 74
}
SCAN_SUCCEEDED=1

printf 'STATUS=PASS\nFLATBED_STATUS=PASS\nSCAN_MODE=FLATBED\nSCAN_SOURCE=Flatbed\nSOURCE_OPTION=%s\nOUTPUT=%s\nADF_STATUS=NOT_TESTED\n' "$source_option" "$OUTPUT"
printf 'SCOPE=flatbed only; ADF remains NOT_TESTED and was not fed\n'