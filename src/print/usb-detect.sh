#!/usr/bin/env bash
# Read-only USB detection. Detection never proves that a printer can print.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=src/lib/common.sh
. "$SCRIPT_DIR/../lib/common.sh"

readonly TARGET_VID='04e8'
readonly TARGET_PID='3419'

if records=$(usb_target_probe "$TARGET_VID" "$TARGET_PID"); then
    usb_root=$(usb_sysfs_root)
    while IFS=$'\t' read -r source device; do
        case "$source" in
            sysfs)
                printf 'DEVICE\tvid=%s\tpid=%s\tbus=%s\tport=%s\n' \
                    "$TARGET_VID" "$TARGET_PID" "$(basename -- "$usb_root")" "$device"
                ;;
            lsusb|lsusb-snapshot)
                printf 'DEVICE\tvid=%s\tpid=%s\tsource=lsusb\n' "$TARGET_VID" "$TARGET_PID"
                ;;
        esac
    done <<< "$records"
    printf 'STATUS=DETECTED\n'
    printf 'NOTE=USB identification only; printing is NOT_TESTED.\n'
    exit 0
fi

printf 'STATUS=NOT_TESTED\n'
printf 'NOTE=Target USB ID was not found; no conclusion about hardware or printing.\n'
exit 1