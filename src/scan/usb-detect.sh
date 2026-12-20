#!/usr/bin/env bash
# Read-only USB identification for candidate scanner 04e8:3419.
# This proves neither SANE enumeration nor a working scan.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=src/lib/common.sh
. "$SCRIPT_DIR/../lib/common.sh"

readonly TARGET_VID='04e8'
readonly TARGET_PID='3419'

found=0
if records=$(usb_target_probe "$TARGET_VID" "$TARGET_PID"); then
    found=1
    while IFS=$'\t' read -r source device; do
        case "$source" in
            sysfs) printf 'USB_DEVICE\tsource=sysfs path=%s\n' "$device" ;;
            lsusb|lsusb-snapshot) printf 'USB_DEVICE source=%s\n' "$source"; break ;;
        esac
    done <<< "$records"
fi
if (( found )); then printf 'USB_DETECTION=DETECTED\n'; else printf 'USB_DETECTION=NOT_TESTED\n'; fi
printf 'SANE_ENUMERATION=NOT_TESTED\nSCAN_FLAT=NOT_TESTED\nSCAN_ADF=NOT_TESTED\n'
printf 'NOTE=USB identification only; it does not prove SANE support or scan success.\n'
(( found ))
