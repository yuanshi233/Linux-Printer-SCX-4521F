#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

COMPONENT=printer
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
ROOT_PREFIX="${OCP_ROOT:-/}"
ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"
root_path() {
    local relative=${1#/}
    if [[ "$ROOT_PREFIX" == "/" ]]; then printf '/%s\n' "$relative"; else printf '%s/%s\n' "$ROOT_PREFIX" "$relative"; fi
}
# Config loading is centralized and strictly parsed by common.sh.
: "${ONECLOUD_CONFIG:=$(root_path /etc/onecloud-printer/onecloud-printer.conf)}"
USB_POLL_MAX=5
VID=04e8
PID=3419
STATE=NOT_TESTED
DETAIL="readiness not evaluated"
load_config || { printf 'invalid configuration' >&2; exit 78; }
export LOG_DIR REPORT_DIR STATUS_FILE BACKUP_DIR
LOG_DIR=$(root_path "${LOG_DIR#/}")
STATE_DIR=$(root_path /var/lib/onecloud-printer)
mkdir -p "$LOG_DIR" "$STATE_DIR/status.d" "$STATE_DIR/reports"
LOG_FILE="$LOG_DIR/printer.log"


load_config
STATE=NOT_TESTED
DETAIL="waiting for USB ${VID}:${PID}, timeout=${USB_WAIT_TIMEOUT}s"
write_status "$STATE" "$DETAIL"
log "starting readiness check; no print action is permitted"

if ! wait_for_usb; then
    STATE=FAIL
    DETAIL="USB ${VID}:${PID} not detected within ${USB_WAIT_TIMEOUT}s; no print test performed"
    write_status "$STATE" "$DETAIL"
    exit 1
fi

STATE=DETECTED
DETAIL="USB ${VID}:${PID} detected; CUPS readiness not yet proven; no print test performed"
write_status "$STATE" "$DETAIL"

if ! command -v systemctl >/dev/null 2>&1; then
    STATE=FAIL
    DETAIL="USB detected; systemctl unavailable; CUPS state unknown; no print test performed"
    write_status "$STATE" "$DETAIL"
    exit 1
fi
if ! systemctl is-active --quiet cups; then
    STATE=FAIL
    DETAIL="USB detected; CUPS is not active; no print test performed"
    write_status "$STATE" "$DETAIL"
    exit 1
fi

STATE=DETECTED
DETAIL="USB detected and CUPS active; queue and client printing remain unverified"
write_status "$STATE" "$DETAIL"
log "readiness check passed at detection level only; CUPS startup is not proof of printing"