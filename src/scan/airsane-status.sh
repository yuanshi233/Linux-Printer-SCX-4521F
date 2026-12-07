#!/usr/bin/env bash
# Read-only AirSane/eSCL/mDNS checks. Never scans.
set -u
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
# shellcheck source=src/scan/scan-common.sh
. "$SCRIPT_DIR/scan-common.sh"

TIMEOUT=${AIRSANE_TIMEOUT:-5}
HOST=${AIRSANE_HOST:-127.0.0.1}
PORT=${AIRSANE_PORT:-8090}
SERVICE_NAME=${AIRSANE_SERVICE_NAME:-AirSane}

case "$TIMEOUT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nNOTE=AIRSANE_TIMEOUT must be numeric.\n'; exit 64 ;;
esac
case "$PORT" in
    ''|*[!0-9]*) printf 'STATUS=FAIL\nNOTE=AIRSANE_PORT must be numeric.\n'; exit 64 ;;
esac
if ! TIMEOUT=$(scan_decimal_in_range "$TIMEOUT" 60) || ! PORT=$(scan_decimal_in_range "$PORT" 65535); then
    printf 'STATUS=FAIL\nNOTE=Invalid AIRSANE_TIMEOUT or AIRSANE_PORT.\n'
    exit 64
fi

have_timeout=0
if command -v timeout >/dev/null 2>&1; then have_timeout=1; fi

http_status=NOT_TESTED
if command -v curl >/dev/null 2>&1; then
    if (( have_timeout )); then
        if scan_with_timeout "$TIMEOUT" curl -fsS --max-time "$TIMEOUT" "http://${HOST}:${PORT}/" >/dev/null 2>&1; then
            http_status=DETECTED
        else
            http_status=FAIL
        fi
    elif curl -fsS --max-time "$TIMEOUT" "http://${HOST}:${PORT}/" >/dev/null 2>&1; then
        http_status=DETECTED
    else
        http_status=FAIL
    fi
fi

mdns_status=NOT_TESTED
if (( have_timeout )) && command -v avahi-browse >/dev/null 2>&1; then
    browse=$(scan_with_timeout "$TIMEOUT" avahi-browse -rt _uscan._tcp 2>/dev/null) || browse=''

    if grep -Fqi -- "$SERVICE_NAME" <<<"$browse"; then
        mdns_status=DETECTED
    else
        mdns_status=FAIL
    fi
fi

sane_status=NOT_TESTED
if (( have_timeout )) && command -v scanimage >/dev/null 2>&1; then
    sane_output=$(scan_with_timeout "$TIMEOUT" scanimage -L 2>/dev/null) || sane_output=''

    grep -q '^device ' <<<"$sane_output" && sane_status=DETECTED
fi

printf 'AIRSANE_HTTP=%s\n' "$http_status"
printf 'MDNS_ESCL_ANNOUNCEMENT=%s\n' "$mdns_status"
printf 'LOCAL_SANE_ENUMERATION=%s\n' "$sane_status"
printf 'CLIENT_DISCOVERY=NOT_TESTED\n'
printf 'CLIENT_SCAN=NOT_TESTED\n'
printf 'MOPRIA_SCAN_COMPATIBILITY=PENDING\n'
printf 'NOTE=HTTP/mDNS status is discovery evidence only; AirSane requires a working local SANE device.\n'

if [[ "$http_status" == FAIL || "$mdns_status" == FAIL ]]; then
    exit 1
fi
if [[ "$http_status" == NOT_TESTED || "$mdns_status" == NOT_TESTED || "$sane_status" == NOT_TESTED ]]; then
    exit 2
fi
exit 0
