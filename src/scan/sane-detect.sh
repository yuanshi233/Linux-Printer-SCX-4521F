#!/usr/bin/env bash
# Read-only SANE layers. Never starts a scan.
set -euo pipefail
umask 077
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
# shellcheck source=src/scan/scan-common.sh
. "$SCRIPT_DIR/scan-common.sh"
umask 027

TARGET_VID=04e8
TARGET_PID=3419
PROBE_TIMEOUT=${SANE_PROBE_TIMEOUT:-10}
USB_ROOT=${USB_SYSFS_ROOT:-/sys/bus/usb/devices}
USB_SNAPSHOT=${USB_LSUSB_SNAPSHOT:-}

case "$PROBE_TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nNOTE=SANE_PROBE_TIMEOUT must be numeric.\n'; exit 64 ;;
esac
if ! PROBE_TIMEOUT=$(scan_decimal_in_range "$PROBE_TIMEOUT" 60); then
    printf 'STATUS=FAIL\nNOTE=SANE_PROBE_TIMEOUT must be between 1 and 60 seconds.\n'
    exit 64
fi

WORK_DIR=''
cleanup() { [[ -z "$WORK_DIR" ]] || rm -rf -- "$WORK_DIR"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
have_timeout=0
if command -v timeout >/dev/null 2>&1; then have_timeout=1; fi
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-sane.XXXXXX")

USB_DETECTION=NOT_TESTED
if [[ -d "$USB_ROOT" ]]; then
    while IFS= read -r -d '' id_vendor; do
        dir=${id_vendor%/idVendor}
        [[ -r "$dir/idProduct" ]] || continue
        IFS= read -r vid < "$id_vendor" || true
        IFS= read -r pid < "$dir/idProduct" || true
        if [[ "${vid,,}" == "$TARGET_VID" && "${pid,,}" == "$TARGET_PID" ]]; then
            USB_DETECTION=DETECTED
            break
        fi
    done < <(find -L "$USB_ROOT" -maxdepth 2 -type f -name idVendor -print0 2>/dev/null)
fi
if [[ "$USB_DETECTION" == NOT_TESTED && -n "$USB_SNAPSHOT" && -r "$USB_SNAPSHOT" ]]; then
    grep -Eqi "ID[[:space:]]+${TARGET_VID}:${TARGET_PID}" "$USB_SNAPSHOT" && USB_DETECTION=DETECTED
elif [[ "$USB_DETECTION" == NOT_TESTED ]] && command -v lsusb >/dev/null 2>&1; then
    lsusb 2>/dev/null | grep -Eqi "ID[[:space:]]+${TARGET_VID}:${TARGET_PID}" && USB_DETECTION=DETECTED
fi

SANE_FIND_SCANNER=NOT_TESTED
if (( have_timeout )) && command -v sane-find-scanner >/dev/null 2>&1; then
    output_file="$WORK_DIR/sane-find-scanner.txt"
    if scan_with_timeout "$PROBE_TIMEOUT" sane-find-scanner >"$output_file" 2>&1 &&
        grep -Eqi 'found USB scanner|found .*scanner|04e8:3419' "$output_file"; then
        SANE_FIND_SCANNER=DETECTED
    else
        SANE_FIND_SCANNER=FAIL
    fi
fi

SANE_ENUMERATION=NOT_TESTED
if (( have_timeout )) && command -v scanimage >/dev/null 2>&1; then
    if output=$(scan_with_timeout "$PROBE_TIMEOUT" scanimage -L 2>&1) && grep -q '^device ' <<<"$output"; then
        SANE_ENUMERATION=DETECTED
    else
        SANE_ENUMERATION=FAIL
    fi
fi

printf 'USB_DETECTION=%s\n' "$USB_DETECTION"
printf 'SANE_FIND_SCANNER=%s\n' "$SANE_FIND_SCANNER"
printf 'SANE_ENUMERATION=%s\n' "$SANE_ENUMERATION"
printf 'SCAN_FLAT=NOT_TESTED\nSCAN_ADF=NOT_TESTED\n'
printf 'PRIMARY_BACKEND=xerox_mfp\n'
printf 'BACKEND_STATUS=Untested for 04e8:3419 in SANE documentation\n'
printf 'NOTE=USB, scanner probe, enumeration, actual scan, and ADF are separate levels.\n'

if [[ "$USB_DETECTION" == NOT_TESTED || "$SANE_FIND_SCANNER" == NOT_TESTED || "$SANE_ENUMERATION" == NOT_TESTED ]]; then
    exit 2
fi
[[ "$SANE_FIND_SCANNER" == FAIL || "$SANE_ENUMERATION" == FAIL ]] && exit 1
exit 0
