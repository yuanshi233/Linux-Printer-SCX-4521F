#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

COMPONENT=printer
ROOT_PREFIX="${OCP_ROOT:-/}"
DEFAULT_CONFIG="/etc/onecloud-printer/config"
CONFIG_FILE="${OCP_CONFIG:-}"
USB_WAIT_TIMEOUT=180
USB_POLL_MAX=5
AUTO_PRINT_TEST=0
VID=04e8
PID=3419
STATE=NOT_TESTED
DETAIL="printer readiness not evaluated"

ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"
root_path() {
    local relative=${1#/}
    if [[ "$ROOT_PREFIX" == "/" ]]; then printf '/%s\n' "$relative"; else printf '%s/%s\n' "$ROOT_PREFIX" "$relative"; fi
}
CONFIG_FILE=${CONFIG_FILE:-$(root_path "$DEFAULT_CONFIG")}
LOG_DIR=$(root_path /var/log/onecloud-printer)
STATE_DIR=$(root_path /var/lib/onecloud-printer)
mkdir -p "$LOG_DIR" "$STATE_DIR/status.d" "$STATE_DIR/reports"
LOG_FILE="$LOG_DIR/printer.log"

log() {
    printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" | tee -a "$LOG_FILE" >&2
}

fsync_file() { sync -f "$1" >/dev/null 2>&1 || sync; }
fsync_dir() { sync -f "$1" >/dev/null 2>&1 || sync; }

write_status() {
    local state=$1 detail=$2
    local component_file="$STATE_DIR/status.d/${COMPONENT}.json"
    local tmp="$component_file.tmp.$$"
    local aggregate="$STATE_DIR/status.json"
    local aggregate_tmp="$aggregate.tmp.$$"
    local sep=""
    {
        printf '  "%s": {\n' "$COMPONENT"
        printf '    "state": "%s",\n' "$state"
        printf '    "detail": "%s",\n' "$detail"
        printf '    "updated_at": "%s"\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf '  }'
    } > "$tmp"
    fsync_file "$tmp"
    mv -f -- "$tmp" "$component_file"
    fsync_dir "$STATE_DIR/status.d"

    (
        command -v flock >/dev/null 2>&1 && exec 9>"$STATE_DIR/.status.lock" && flock 9
        {
            printf '{\n  "generated_at": "%s",\n  "components": {\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
            for file in "$STATE_DIR"/status.d/*.json; do
                [[ -f "$file" ]] || continue
                printf '%s' "$sep"
                cat "$file"
                sep=',\n'
            done
            printf '\n  }\n}\n'
        } > "$aggregate_tmp"
        fsync_file "$aggregate_tmp"
        mv -f -- "$aggregate_tmp" "$aggregate"
        fsync_dir "$STATE_DIR"
    )
}

on_exit() {
    local rc=$?
    if ((rc != 0)); then
        log "service failed rc=$rc state=$STATE detail=$DETAIL"
    fi
}
trap on_exit EXIT

load_config() {
    if [[ -f "$CONFIG_FILE" ]]; then
        # The deployed config is root-owned. It may set only operational values.
        # shellcheck disable=SC1090
        source "$CONFIG_FILE"
        log "loaded config $CONFIG_FILE"
    else
        log "config absent; using safe defaults"
    fi
    [[ "$USB_WAIT_TIMEOUT" =~ ^[0-9]+$ ]] && ((USB_WAIT_TIMEOUT <= 3600)) || {
        log "invalid USB_WAIT_TIMEOUT; using 180"
        USB_WAIT_TIMEOUT=180
    }
    [[ "$USB_POLL_MAX" =~ ^[0-9]+$ ]] && ((USB_POLL_MAX >= 1 && USB_POLL_MAX <= 60)) || USB_POLL_MAX=5
    case "$AUTO_PRINT_TEST" in 0) ;; *) log "AUTO_PRINT_TEST=$AUTO_PRINT_TEST ignored; automatic print is disabled" ;; esac
}

usb_present() {
    if command -v lsusb >/dev/null 2>&1 && lsusb -d "${VID}:${PID}" 2>/dev/null | grep -q .; then
        return 0
    fi
    local dev
    for dev in "$(root_path /sys/bus/usb/devices)"/*; do
        [[ -r "$dev/idVendor" && -r "$dev/idProduct" ]] || continue
        if [[ "$(cat "$dev/idVendor")" == "$VID" && "$(cat "$dev/idProduct")" == "$PID" ]]; then
            return 0
        fi
    done
    return 1
}

wait_for_usb() {
    local elapsed=0 delay=1
    while ((elapsed <= USB_WAIT_TIMEOUT)); do
        if usb_present; then
            log "USB ${VID}:${PID} detected after ${elapsed}s"
            return 0
        fi
        ((elapsed >= USB_WAIT_TIMEOUT)) && break
        sleep "$delay"
        elapsed=$((elapsed + delay))
        ((delay < USB_POLL_MAX)) && delay=$((delay + 1))
    done
    return 1
}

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