#!/usr/bin/env bash
# Read-only USB detection. Detection never proves that a printer can print.
set -euo pipefail

readonly TARGET_VID='04e8'
readonly TARGET_PID='3419'
readonly USB_ROOT="${USB_SYSFS_ROOT:-/sys/bus/usb/devices}"
readonly USB_SNAPSHOT="${USB_LSUSB_SNAPSHOT:-}"

found=0
if [[ -d "$USB_ROOT" ]]; then
    while IFS= read -r -d '' id_vendor; do
        dir=${id_vendor%/idVendor}
        [[ -r "$dir/idProduct" ]] || continue
        IFS= read -r vid < "$id_vendor" || true
        IFS= read -r pid < "$dir/idProduct" || true
        if [[ "${vid,,}" == "$TARGET_VID" && "${pid,,}" == "$TARGET_PID" ]]; then
            found=1
            printf 'DEVICE\tvid=%s\tpid=%s\tbus=%s\tport=%s\n' \
                "$TARGET_VID" "$TARGET_PID" \
                "$(basename "$(dirname "$dir")")" "$(basename "$dir")"
        fi
    done < <(find "$USB_ROOT" -maxdepth 2 -type f -name idVendor -print0 2>/dev/null)
fi

if (( ! found )) && [[ -n "$USB_SNAPSHOT" && -r "$USB_SNAPSHOT" ]]; then
    while IFS= read -r line; do
        if [[ "$line" =~ [Ii][Dd][[:space:]]+${TARGET_VID}:${TARGET_PID} ]]; then
            found=1
            printf 'DEVICE\tvid=%s\tpid=%s\tsource=lsusb\n' "$TARGET_VID" "$TARGET_PID"
        fi
    done < "$USB_SNAPSHOT"
elif (( ! found )) && command -v lsusb >/dev/null 2>&1; then
    while IFS= read -r line; do
        if [[ "$line" =~ [Ii][Dd][[:space:]]+${TARGET_VID}:${TARGET_PID} ]]; then
            found=1
            printf 'DEVICE\tvid=%s\tpid=%s\tsource=lsusb\n' "$TARGET_VID" "$TARGET_PID"
        fi
    done < <(lsusb 2>/dev/null || true)
fi

if (( found )); then
    printf 'STATUS=DETECTED\n'
    printf 'NOTE=USB identification only; printing is NOT_TESTED.\n'
    exit 0
fi

printf 'STATUS=NOT_TESTED\n'
printf 'NOTE=Target USB ID was not found; no conclusion about hardware or printing.\n'
exit 1