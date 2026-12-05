#!/usr/bin/env bash
# Explicitly guarded flatbed scan. Default behavior is refusal/skip.
set -euo pipefail

CONFIG=${ONECLOUD_CONFIG:-/etc/onecloud-printer/onecloud-printer.conf}
DEVICE=${SCAN_DEVICE:-}
OUTPUT=${SCAN_OUTPUT:-}
TIMEOUT=${SCAN_TIMEOUT:-60}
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

auto_scan=0
if [[ -r "$CONFIG" ]]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
    auto_scan=${AUTO_SCAN_TEST:-0}
fi
if [[ -n "${AUTO_SCAN_TEST:-}" ]]; then
    auto_scan=$AUTO_SCAN_TEST
fi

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
if [[ -z "$OUTPUT" ]]; then
    OUTPUT="${TMPDIR:-/tmp}/onecloud-flat-$(date -u +%Y%m%dT%H%M%SZ)-$@.png"
fi

args=(scanimage)
[[ -n "$DEVICE" ]] && args+=(-d "$DEVICE")
args+=(--format=png --output-file="$OUTPUT")
if command -v timeout >/dev/null 2>&1; then
    timeout "$TIMEOUT" "${args[@]}"
else
    "${args[@]}"
fi

printf 'STATUS=PASS\nOUTPUT=%s\n' "$OUTPUT"
printf 'SCOPE=flatbed only; ADF remains NOT_TESTED\n'
