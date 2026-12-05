#!/usr/bin/env bash
set -Eeuo pipefail
umask 027
COMPONENT=scan
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$SCRIPT_DIR/lib/common.sh"
VID=04e8
PID=3419
load_service_config "$COMPONENT"
write_status "$COMPONENT" NOT_TESTED "waiting for scanner USB ${VID}:${PID}; no scan or ADF feed is permitted"
if ! wait_for_usb "$VID" "$PID"; then
    write_status "$COMPONENT" FAIL "scanner USB ${VID}:${PID} not detected; no scan performed"
    exit 1
fi
write_status "$COMPONENT" DETECTED "scanner USB detected; SANE enumeration and actual scans remain unverified"
if ! command -v scanimage >/dev/null 2>&1 || ! command -v timeout >/dev/null 2>&1; then
    write_status "$COMPONENT" FAIL "scanner USB detected but scanimage or timeout is unavailable; no scan performed"
    exit 1
fi
if enumeration=$(timeout --kill-after=2s 20s scanimage -L 2>&1) && grep -q '^device ' <<< "$enumeration"; then
    write_status "$COMPONENT" DETECTED "SANE listed a scanner; actual flatbed scan and ADF remain unverified"
    exit 0
fi
write_status "$COMPONENT" FAIL "scanner USB detected but SANE enumeration failed; no scan performed"
exit 1