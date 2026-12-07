#!/usr/bin/env bash
# Source paths, destination paths and permissions for managed files.
# shellcheck disable=SC2034
PROJECT_FILES=(
    '0755 src/service-printer.sh usr/local/lib/onecloud-printer/service-printer.sh'
    '0755 src/service-scan.sh usr/local/lib/onecloud-printer/service-scan.sh'
    '0755 src/diagnose.sh usr/local/lib/onecloud-printer/service-diagnose.sh'
    '0644 src/lib/common.sh usr/local/lib/onecloud-printer/lib/common.sh'
    '0755 src/build-detect.sh usr/local/lib/onecloud-printer/build-detect.sh'
    '0755 src/print/usb-detect.sh usr/local/lib/onecloud-printer/print/usb-detect.sh'
    '0755 src/print/cups-status.sh usr/local/lib/onecloud-printer/print/cups-status.sh'
    '0755 src/print/cups-setup.sh usr/local/lib/onecloud-printer/print/cups-setup.sh'
    '0755 src/print/print-test.sh usr/local/lib/onecloud-printer/print/print-test.sh'
    '0755 src/scan/usb-detect.sh usr/local/lib/onecloud-printer/scan/usb-detect.sh'
    '0755 src/scan/sane-detect.sh usr/local/lib/onecloud-printer/scan/sane-detect.sh'
    '0644 src/scan/scan-common.sh usr/local/lib/onecloud-printer/scan/scan-common.sh'
    '0755 src/scan/scan-flat.sh usr/local/lib/onecloud-printer/scan/scan-flat.sh'
    '0755 src/scan/scan-adf.sh usr/local/lib/onecloud-printer/scan/scan-adf.sh'
    '0755 src/scan/pdf-merge.sh usr/local/lib/onecloud-printer/scan/pdf-merge.sh'
    '0755 src/scan/airsane-status.sh usr/local/lib/onecloud-printer/scan/airsane-status.sh'
    '0755 src/network/ipp-status.sh usr/local/lib/onecloud-printer/network/ipp-status.sh'
    '0755 src/network/avahi-status.sh usr/local/lib/onecloud-printer/network/avahi-status.sh'
    '0755 src/network/client-acceptance.sh usr/local/lib/onecloud-printer/network/client-acceptance.sh'
    '0755 src/network/mobile-print-status.sh usr/local/lib/onecloud-printer/network/mobile-print-status.sh'
    '0644 src/network/mobile-print.test usr/local/lib/onecloud-printer/network/mobile-print.test'
    '0755 install/backup.sh usr/local/lib/onecloud-printer/backup.sh'
    '0755 install/restore.sh usr/local/lib/onecloud-printer/restore.sh'
    '0644 install/onecloud-printer.service etc/systemd/system/onecloud-printer.service'
    '0644 install/onecloud-scan.service etc/systemd/system/onecloud-scan.service'
    '0644 install/onecloud-diagnose.service etc/systemd/system/onecloud-diagnose.service'
    '0644 install/99-onecloud-printer.rules etc/udev/rules.d/99-onecloud-printer.rules'
    '0644 install/logrotate.conf etc/logrotate.d/onecloud-printer'
)

PROJECT_UNITS=(onecloud-printer.service onecloud-scan.service onecloud-diagnose.service)
