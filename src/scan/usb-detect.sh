#!/usr/bin/env bash
# Read-only USB identification for candidate scanner 04e8:3419.
# This proves neither SANE enumeration nor a working scan.
set -euo pipefail

readonly TARGET_VID='04e8'
readonly TARGET_PID='3419'
readonly USB_ROOT="${USB_SYSFS_ROOT:-/sys/bus/usb/devices}"
readonly USB_SNAPSHOT="${USB_LSUSB_SNAPSHOT:-}"

found=0
emit_device() {
    found=1
    printf 'USB_DEVICE\t%s\n' "$1"
}

if [[ -d "$USB_ROOT" ]]; then
    while IFS= read -r -d '' id_vendor; do
        dir=${id_vendor%/idVendor}
        [[ -r "$dir/idProduct" ]] || continue
        IFS= read -r vid < "$id_vendor" || true
        IFS= read -r pid < "$dir/idProduct" || true
        if [[ "${vid,,}" == "$TARGET_VID" && "${pid,,}" == "$TARGET_PID" ]]; then
            emit_device "source=sysfs path=$(basename -- "$dir")"
        fi
    done < <(find -L "$USB_ROOT" -maxdepth 2 -type f -name idVendor -print0 2>/dev/null)
fi

if (( ! found )) && [[ -n "$USB_SNAPSHOT" && -r "$USB_SNAPSHOT" ]]; then
    if grep -Eqi "ID[[:space:]]+${TARGET_VID}:${TARGET_PID}" "$USB_SNAPSHOT"; then
        found=1
        printf 'USB_DEVICE source=lsusb-snapshot\n'
    fi
elif (( ! found )) && command -v lsusb >/dev/null 2>&1; then
    if lsusb 2>/dev/null | grep -Eqi "ID[[:space:]]+${TARGET_VID}:${TARGET_PID}"; then
        found=1
        printf 'USB_DEVICE source=lsusb\n'
    fi
fi
if (( found )); then printf 'USB_DETECTION=DETECTED\n'; else printf 'USB_DETECTION=NOT_TESTED\n'; fi
printf 'SANE_ENUMERATION=NOT_TESTED\nSCAN_FLAT=NOT_TESTED\nSCAN_ADF=NOT_TESTED\n'
printf 'NOTE=USB identification only; it does not prove SANE support or scan success.\n'
(( found ))
