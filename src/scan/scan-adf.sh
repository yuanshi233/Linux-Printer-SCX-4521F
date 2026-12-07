#!/usr/bin/env bash
# Explicitly guarded ADF scan. Default behavior is refusal/skip.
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
OUTPUT_DIR=${SCAN_OUTPUT_DIR:-}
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
Usage: scan-adf.sh --confirm [--device SANE_DEVICE] [--output-dir DIR]

Refuses unless --confirm is supplied and AUTO_ADF_TEST=1. This can feed paper;
run it only as an explicit operator-authorized test with paper loaded.
Output directory must be new or empty.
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
    printf 'STATUS=SKIPPED\nADF_STATUS=SKIPPED\nFLATBED_STATUS=NOT_TESTED\n'
    printf 'NOTE=Requires --confirm and AUTO_ADF_TEST=1; no ADF feed or scan was started.\n'
    exit 0
fi
if ! command -v scanimage >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\nADF_STATUS=NOT_TESTED\nFLATBED_STATUS=NOT_TESTED\nNOTE=scanimage is unavailable; no ADF feed or scan was started.\n'
    exit 2
fi
case "$TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be numeric; no ADF feed or scan was started.\n'; exit 64 ;;
esac
if ! TIMEOUT=$(scan_decimal_in_range "$TIMEOUT" 600); then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=SCAN_TIMEOUT must be between 1 and 600 seconds; no ADF feed or scan was started.\n'
    exit 64
fi
command -v timeout >/dev/null 2>&1 || { printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=timeout is required for bounded scanning; no ADF scan was started.\n'; exit 69; }
[[ -n "$DEVICE" && "$DEVICE" != *$'\n'* ]] || { printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=A SANE device must be supplied explicitly; no ADF scan was started.\n'; exit 64; }
[[ -z "$OUTPUT_DIR" || "$OUTPUT_DIR" != *$'\n'* ]] || { printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Output directory is invalid; no ADF scan was started.\n'; exit 64; }

command -v python3 >/dev/null 2>&1 || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=python3 is required to validate PNG output; no ADF scan was started.\n'
    exit 69
}
source_option=$(confirm_scan_source ADF) || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=%s; no ADF scan was started.\n' "$source_option"
    exit 1
}

if [[ -z "$OUTPUT_DIR" ]]; then
    AUTO_OUTPUT_DIR=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-adf.XXXXXX") || {
        printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Cannot create a private output directory; no ADF scan was started.\n'
        exit 73
    }
    OUTPUT_DIR="$AUTO_OUTPUT_DIR/pages"
fi
output_target=$OUTPUT_DIR
while :; do
    output_target=${output_target%"${output_target##*[!/]}"}
    [[ $output_target == */. ]] || break
    output_target=${output_target%/.}
done
output_target=${output_target:-/}
if [[ -L "$output_target" || ( -e "$output_target" && ! -d "$output_target" ) ]]; then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Refusing symlink or non-directory output target; no ADF scan was started.\n'
    exit 64
fi
shopt -s nullglob dotglob
existing=("$output_target"/*)
if (( ${#existing[@]} )); then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Output directory is not empty; no ADF scan was started.\n'
    exit 64
fi
output_target=$(realpath -m -- "$output_target") &&
    output_parent=$(dirname -- "$output_target") && mkdir -p -- "$output_parent" || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Cannot create the output parent directory; no ADF scan was started.\n'
    exit 73
}
# Stage on the destination filesystem so publication is a single rename.
WORK_DIR=$(mktemp -d -- "$output_parent/.onecloud-adf-work.XXXXXX") || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Cannot create a private staging directory; no ADF scan was started.\n'
    exit 73
}
STAGING_DIR="$WORK_DIR/pages"
mkdir -- "$STAGING_DIR" || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Cannot create ADF staging directory; no ADF scan was started.\n'
    exit 73
}

if [[ -d "$output_target" ]] &&
    ! { chown --reference="$output_target" -- "$STAGING_DIR" && chmod --reference="$output_target" -- "$STAGING_DIR"; }; then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nNOTE=Cannot preserve output directory ownership or mode; no ADF scan was started.\n'
    exit 73
fi

scan_rc=0
# scanimage treats the entire batch path as a printf format.
batch_pattern=${STAGING_DIR//%/%%}/page-%04d.png
scanimage_bounded "--$source_option=ADF" --format=png --batch="$batch_pattern" || scan_rc=$?
if (( scan_rc != 0 )); then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nSCAN_SOURCE=ADF\nNOTE=scanimage failed (exit %s); no ADF output was accepted.\n' "$scan_rc"
    exit 1
fi

pages=("$STAGING_DIR"/page-*.png)
if (( ${#pages[@]} == 0 )); then
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nSCAN_SOURCE=ADF\nNOTE=scanimage returned success but produced no ADF pages.\n'
    exit 1
fi
for page in "${pages[@]}"; do
    if ! validate_png "$page"; then
        printf 'STATUS=FAIL\nADF_STATUS=FAIL\nSCAN_SOURCE=ADF\nNOTE=ADF output page is empty, truncated, or not PNG: %s\n' "$(basename -- "$page")"
        exit 1
    fi
done

mv -fT -- "$STAGING_DIR" "$output_target" || {
    printf 'STATUS=FAIL\nADF_STATUS=FAIL\nSCAN_SOURCE=ADF\nNOTE=Validated ADF batch could not be stored.\n'
    exit 74
}
SCAN_SUCCEEDED=1

printf 'STATUS=PASS\nADF_STATUS=PASS\nSCAN_MODE=ADF\nSCAN_SOURCE=ADF\nSOURCE_OPTION=%s\nOUTPUT_DIR=%s\nPAGE_COUNT=%s\nFLATBED_STATUS=NOT_TESTED\n' "$source_option" "$OUTPUT_DIR" "${#pages[@]}"
printf 'SCOPE=ADF only; inspect page count, order, and completeness\n'