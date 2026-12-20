#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
COMPONENT=printer
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$SCRIPT_DIR/lib/common.sh"
VID=04e8
PID=3419
load_service_config "$COMPONENT"
write_status "$COMPONENT" NOT_TESTED "waiting for printer USB ${VID}:${PID}; no print action permitted"
if ! wait_for_usb "$VID" "$PID"; then
    write_status "$COMPONENT" FAIL "printer USB ${VID}:${PID} not detected; no print test performed"
    exit 1
fi
write_status "$COMPONENT" DETECTED "printer USB detected; CUPS readiness and client printing remain unverified"
if ! command -v timeout >/dev/null 2>&1 || ! command -v systemctl >/dev/null 2>&1; then
    write_status "$COMPONENT" FAIL "printer USB detected but timeout or systemctl is unavailable; no CUPS probe or print performed"
    exit 69
fi
if timeout --kill-after=2s 20s systemctl is-active --quiet cups; then
    write_status "$COMPONENT" DETECTED "USB detected and CUPS active; queue and client printing remain unverified"
    exit 0
fi
write_status "$COMPONENT" FAIL "USB detected but CUPS is unavailable or inactive; no print test performed"
exit 1