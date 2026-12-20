#!/usr/bin/env bash
# Queue setup is dry-run by default and never installs packages.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
umask 027

APPLY=0
QUEUE='onecloud-scx4521f'
PPD=''
DEVICE_URI=''

usage() {
    printf 'Usage: %s [--apply --queue NAME --ppd PATH --device-uri URI]\n' "$0" >&2
}

while (( $# )); do
    case "$1" in
        --apply) APPLY=1 ;;
        --queue) [[ $# -ge 2 ]] || { usage; exit 2; }; QUEUE=$2; shift ;;
        --ppd) [[ $# -ge 2 ]] || { usage; exit 2; }; PPD=$2; shift ;;
        --device-uri) [[ $# -ge 2 ]] || { usage; exit 2; }; DEVICE_URI=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage; exit 2 ;;
    esac
    shift
done

missing=()
for cmd in lpadmin lpstat; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
[[ -n "$PPD" && -r "$PPD" ]] || missing+=("readable PPD path")
if [[ -n "$PPD" && -r "$PPD" ]]; then
    grep -Eqi '^[[:space:]]*\*cupsFilter.*rastertoqpdl' "$PPD" || missing+=("SpliX PPD cupsFilter")
fi

printf 'QUEUE=%s\n' "$QUEUE"
printf 'PPD=%s\n' "${PPD:-<not supplied>}"
printf 'MODE=%s\n' "$([[ $APPLY -eq 1 ]] && printf apply || printf dry-run)"
printf 'DEVICE_URI=%s\n' "${DEVICE_URI:-<not supplied>}"

if (( ${#missing[@]} )); then
    printf 'DEPENDENCIES_MISSING=%s\n' "${missing[*]}"
    printf 'STATUS=NOT_TESTED\n'
    if (( APPLY )); then
        printf 'NOTE=Queue was not created; printing remains NOT_TESTED.\n'
        exit 1
    fi
    exit 0
fi

if [[ -z $DEVICE_URI ]]; then
    printf 'STATUS=NOT_TESTED\n'
    printf 'NOTE=An explicit USB device URI is required; no queue was created.\n'
    (( APPLY )) && exit 1
    exit 0
fi
if [[ ! $DEVICE_URI =~ ^usb://[^[:space:]]+$ ]]; then
    printf 'STATUS=FAIL\nNOTE=Only an explicit USB device URI is accepted.\n'
    exit 64
fi
if [[ $DEVICE_URI =~ ^usb://.*(/dev/null|%2Fdev%2Fnull) ]]; then
    printf 'STATUS=FAIL\nNOTE=Refusing file or null-like USB URI.\n'
    exit 64
fi
if (( ! APPLY )); then
    printf 'STATUS=NOT_TESTED\n'
    printf 'NOTE=Dry run only; no queue changes were made.\n'
    exit 0
fi

if lpstat -p "$QUEUE" >/dev/null 2>&1; then
    printf 'STATUS=SKIPPED\n'
    printf 'NOTE=Queue already exists; it was not replaced.\n'
    exit 0
fi

rc=0
lpadmin -p "$QUEUE" -E -v "$DEVICE_URI" -P "$PPD" || rc=$?
if (( rc != 0 )); then
    printf 'STATUS=FAIL\nNOTE=lpadmin failed (exit %s); actual printing remains NOT_TESTED.\n' "$rc"
    exit "$rc"
fi
printf 'STATUS=DETECTED\n'
printf 'NOTE=Queue creation was attempted; actual printing remains NOT_TESTED.\n'