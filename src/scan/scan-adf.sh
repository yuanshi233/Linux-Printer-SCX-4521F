#!/usr/bin/env bash
# Explicitly guarded ADF scan. Default behavior is refusal/skip.
set -euo pipefail

CONFIG=${ONECLOUD_CONFIG:-/etc/onecloud-printer/onecloud-printer.conf}
DEVICE=${SCAN_DEVICE:-}
OUTPUT_DIR=${SCAN_OUTPUT_DIR:-}
TIMEOUT=${SCAN_TIMEOUT:-120}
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

auto_adf=0
if [[ -r "$CONFIG" ]]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
    auto_adf=${AUTO_ADF_TEST:-0}
fi
if [[ -n "${AUTO_ADF_TEST:-}" ]]; then
    auto_adf=$AUTO_ADF_TEST
fi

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
if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="${TMPDIR:-/tmp}/onecloud-adf-$(date -u +%Y%m%dT%H%M%SZ)-$@"
fi
mkdir -p -- "$OUTPUT_DIR"

args=(scanimage)
[[ -n "$DEVICE" ]] && args+=(-d "$DEVICE")
args+=(--batch="$OUTPUT_DIR/page-%04d.png" --format=png)
if command -v timeout >/dev/null 2>&1; then
    timeout "$TIMEOUT" "${args[@]}"
else
    "${args[@]}"
fi

printf 'STATUS=PASS\nOUTPUT_DIR=%s\n' "$OUTPUT_DIR"
printf 'SCOPE=ADF only; inspect page count, order, and completeness\n'
