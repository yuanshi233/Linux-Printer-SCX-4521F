#!/usr/bin/env bash
# Read-only AirSane/eSCL/mDNS checks. Never scans.
set -u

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
if ((TIMEOUT < 1 || TIMEOUT > 60 || PORT < 1 || PORT > 65535)); then
    printf 'STATUS=FAIL\nNOTE=Invalid AIRSANE_TIMEOUT or AIRSANE_PORT.\n'
    exit 64
fi

http_status=NOT_TESTED
if command -v curl >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
        if timeout "$TIMEOUT" curl -fsS --max-time "$TIMEOUT" "http://${HOST}:${PORT}/" >/dev/null 2>&1; then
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
if command -v avahi-browse >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
        browse=$(timeout "$TIMEOUT" avahi-browse -rt _uscan._tcp 2>/dev/null) || browse=''
    else
        browse=$(avahi-browse -rt _uscan._tcp 2>/dev/null) || browse=''
    fi
    if grep -Fqi -- "$SERVICE_NAME" <<<"$browse"; then
        mdns_status=DETECTED
    else
        mdns_status=FAIL
    fi
fi

sane_status=NOT_TESTED
if command -v scanimage >/dev/null 2>&1; then
    if command -v timeout >/dev/null 2>&1; then
        sane_output=$(timeout "$TIMEOUT" scanimage -L 2>/dev/null) || sane_output=''
    else
        sane_output=$(scanimage -L 2>/dev/null) || sane_output=''
    fi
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
