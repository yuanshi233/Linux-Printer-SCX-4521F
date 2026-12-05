#!/usr/bin/env bash
# Shared, dependency-light primitives for OneCloud Printer scripts.

ONECLOUD_DIAGNOSTIC_STATES=(
    NOT_TESTED DETECTED PASS FAIL SKIPPED SIMULATED INCOMPLETE
)

config_defaults() {
    : "${AUTO_PRINT_TEST:=0}"
    : "${AUTO_SCAN_TEST:=0}"
    : "${AUTO_ADF_TEST:=0}"
    : "${USB_WAIT_TIMEOUT:=180}"
    : "${RETRY_MAX_ATTEMPTS:=3}"
    : "${RETRY_BASE_DELAY_SECONDS:=2}"
    : "${RETRY_MAX_DELAY_SECONDS:=30}"
    : "${LOG_DIR:=/var/log/onecloud-printer}"
    : "${REPORT_DIR:=/var/lib/onecloud-printer/reports}"
    : "${STATUS_FILE:=/var/lib/onecloud-printer/status.json}"
    : "${BACKUP_DIR:=/var/lib/onecloud-printer/backup}"
    : "${SOFTWARE_VERSION:=0.1.0-phase1}"
}

config_path() {
    if [[ -n ${ONECLOUD_CONFIG:-} ]]; then
        printf '%s\n' "$ONECLOUD_CONFIG"
    elif [[ -r /etc/onecloud-printer/onecloud-printer.conf ]]; then
        printf '%s\n' /etc/onecloud-printer/onecloud-printer.conf
    elif [[ -r "$ONECLOUD_PROJECT_ROOT/config/onecloud-printer.conf" ]]; then
        printf '%s\n' "$ONECLOUD_PROJECT_ROOT/config/onecloud-printer.conf"
    else
        printf '%s\n' /etc/onecloud-printer/onecloud-printer.conf
    fi
}

valid_uint() {
    [[ $1 =~ ^[0-9]+$ ]]
}

validate_config() {
    local ok=0
    [[ $AUTO_PRINT_TEST == 0 || $AUTO_PRINT_TEST == 1 ]] || { printf 'Invalid AUTO_PRINT_TEST: expected 0 or 1\n' >&2; ok=1; }
    [[ $AUTO_SCAN_TEST == 0 || $AUTO_SCAN_TEST == 1 ]] || { printf 'Invalid AUTO_SCAN_TEST: expected 0 or 1\n' >&2; ok=1; }
    [[ $AUTO_ADF_TEST == 0 || $AUTO_ADF_TEST == 1 ]] || { printf 'Invalid AUTO_ADF_TEST: expected 0 or 1\n' >&2; ok=1; }
    valid_uint "$USB_WAIT_TIMEOUT" || { printf 'Invalid USB_WAIT_TIMEOUT: expected a non-negative integer\n' >&2; ok=1; }
    valid_uint "$RETRY_MAX_ATTEMPTS" || { printf 'Invalid RETRY_MAX_ATTEMPTS: expected a non-negative integer\n' >&2; ok=1; }
    valid_uint "$RETRY_BASE_DELAY_SECONDS" || { printf 'Invalid RETRY_BASE_DELAY_SECONDS: expected a non-negative integer\n' >&2; ok=1; }
    valid_uint "$RETRY_MAX_DELAY_SECONDS" || { printf 'Invalid RETRY_MAX_DELAY_SECONDS: expected a non-negative integer\n' >&2; ok=1; }
    if (( RETRY_MAX_ATTEMPTS < 1 )); then
        printf 'Invalid RETRY_MAX_ATTEMPTS: must be at least 1\n' >&2
        ok=1
    fi
    if (( RETRY_BASE_DELAY_SECONDS > RETRY_MAX_DELAY_SECONDS )); then
        printf 'Invalid retry delays: base must not exceed maximum\n' >&2
        ok=1
    fi
    [[ -n ${LOG_DIR:-} ]] || { printf 'Invalid LOG_DIR: must not be empty\n' >&2; ok=1; }
    [[ -n ${REPORT_DIR:-} ]] || { printf 'Invalid REPORT_DIR: must not be empty\n' >&2; ok=1; }
    [[ -n ${STATUS_FILE:-} ]] || { printf 'Invalid STATUS_FILE: must not be empty\n' >&2; ok=1; }
    [[ -n ${BACKUP_DIR:-} ]] || { printf 'Invalid BACKUP_DIR: must not be empty\n' >&2; ok=1; }
    [[ -n ${SOFTWARE_VERSION:-} ]] || { printf 'Invalid SOFTWARE_VERSION: must not be empty\n' >&2; ok=1; }
    return "$ok"
}

# Call in the consuming shell, never command substitution. Caller environment
# wins over the selected file, which wins over built-in defaults.
load_config() {
    local path explicit=0
    local saved_auto_print=${AUTO_PRINT_TEST+x}
    local saved_auto_scan=${AUTO_SCAN_TEST+x}
    local saved_auto_adf=${AUTO_ADF_TEST+x}
    local saved_usb_wait=${USB_WAIT_TIMEOUT+x}
    local saved_retry_max=${RETRY_MAX_ATTEMPTS+x}
    local saved_retry_base=${RETRY_BASE_DELAY_SECONDS+x}
    local saved_retry_delay=${RETRY_MAX_DELAY_SECONDS+x}
    local saved_log=${LOG_DIR+x}
    local saved_report=${REPORT_DIR+x}
    local saved_status=${STATUS_FILE+x}
    local saved_backup=${BACKUP_DIR+x}
    local saved_version=${SOFTWARE_VERSION+x}
    local env_auto_print=${AUTO_PRINT_TEST-}
    local env_auto_scan=${AUTO_SCAN_TEST-}
    local env_auto_adf=${AUTO_ADF_TEST-}
    local env_usb_wait=${USB_WAIT_TIMEOUT-}
    local env_retry_max=${RETRY_MAX_ATTEMPTS-}
    local env_retry_base=${RETRY_BASE_DELAY_SECONDS-}
    local env_retry_delay=${RETRY_MAX_DELAY_SECONDS-}
    local env_log=${LOG_DIR-}
    local env_report=${REPORT_DIR-}
    local env_status=${STATUS_FILE-}
    local env_backup=${BACKUP_DIR-}
    local env_version=${SOFTWARE_VERSION-}

    path=$(config_path)
    [[ -n ${ONECLOUD_CONFIG:-} ]] && explicit=1
    config_defaults
    if [[ -r $path ]]; then
        . "$path" || { printf 'Failed to load config: %s\n' "$path" >&2; return 1; }
    elif (( explicit )); then
        printf 'Config file not readable: %s\n' "$path" >&2
        return 1
    fi
    [[ -n $saved_auto_print ]] && AUTO_PRINT_TEST=$env_auto_print
    [[ -n $saved_auto_scan ]] && AUTO_SCAN_TEST=$env_auto_scan
    [[ -n $saved_auto_adf ]] && AUTO_ADF_TEST=$env_auto_adf
    [[ -n $saved_usb_wait ]] && USB_WAIT_TIMEOUT=$env_usb_wait
    [[ -n $saved_retry_max ]] && RETRY_MAX_ATTEMPTS=$env_retry_max
    [[ -n $saved_retry_base ]] && RETRY_BASE_DELAY_SECONDS=$env_retry_base
    [[ -n $saved_retry_delay ]] && RETRY_MAX_DELAY_SECONDS=$env_retry_delay
    [[ -n $saved_log ]] && LOG_DIR=$env_log
    [[ -n $saved_report ]] && REPORT_DIR=$env_report
    [[ -n $saved_status ]] && STATUS_FILE=$env_status
    [[ -n $saved_backup ]] && BACKUP_DIR=$env_backup
    [[ -n $saved_version ]] && SOFTWARE_VERSION=$env_version
    validate_config
}

is_valid_state() {
    local state=$1 item
    for item in "${ONECLOUD_DIAGNOSTIC_STATES[@]}"; do
        [[ $state == "$item" ]] && return 0
    done
    return 1
}

validate_state() {
    if is_valid_state "$1"; then
        return 0
    fi
    printf 'Invalid diagnostic state: %s\n' "$1" >&2
    return 2
}

json_escape() {
    local value=${1-}
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//$'\n'/\\n}
    value=${value//$'\r'/\\r}
    value=${value//$'\t'/\\t}
    value=${value//$'\b'/\\b}
    value=${value//$'\f'/\\f}
    printf '%s' "$value"
}

timestamp_iso8601() {
    date -u '+%Y-%m-%dT%H:%M:%SZ'
}

uuid_generate() {
    if command -v uuidgen >/dev/null 2>&1; then
        uuidgen | tr '[:upper:]' '[:lower:]'
        return 0
    fi
    if [[ -r /proc/sys/kernel/random/uuid ]]; then
        cat /proc/sys/kernel/random/uuid
        return 0
    fi
    local raw hash
    raw="${EPOCHREALTIME:-$(date +%s%N)}:${BASHPID:-$$}:${RANDOM}${RANDOM}:${RANDOM}"
    hash=$(printf '%s' "$raw" | sha256sum | cut -d' ' -f1)
    printf '%s-%s-%s-%s-%s\n' "${hash:0:8}" "${hash:8:4}" "${hash:12:4}" "${hash:16:4}" "${hash:20:12}"
}

get_boot_id() {
    local file=${ONECLOUD_BOOT_ID_FILE:-/proc/sys/kernel/random/boot_id}
    if [[ -r $file ]]; then
        tr -d '\r\n' < "$file"
        printf '\n'
    else
        printf 'unknown\n'
    fi
}

get_software_version() {
    if [[ -n ${SOFTWARE_VERSION:-} ]]; then
        printf '%s\n' "$SOFTWARE_VERSION"
    elif [[ -r "$ONECLOUD_PROJECT_ROOT/VERSION" ]]; then
        head -n 1 "$ONECLOUD_PROJECT_ROOT/VERSION"
    elif command -v git >/dev/null 2>&1 && git -C "$ONECLOUD_PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        git -C "$ONECLOUD_PROJECT_ROOT" describe --tags --always --dirty 2>/dev/null || printf 'unknown\n'
    else
        printf 'unknown\n'
    fi
}

log_message() {
    local line
    line="$(timestamp_iso8601) [$1] ${*:2}"
    if [[ ${ONECLOUD_LOG_TO_FILE:-1} == 1 && -n ${LOG_DIR:-} ]]; then
        mkdir -p -- "$LOG_DIR" 2>/dev/null || true
        printf '%s\n' "$line" >> "$LOG_DIR/onecloud-printer.log" 2>/dev/null || true
    fi
    printf '%s\n' "$line" >&2
}

log_info() { log_message INFO "$*"; }
log_warn() { log_message WARN "$*"; }
log_error() { log_message ERROR "$*"; }

init_runtime_dirs() {
    mkdir -p -- "$LOG_DIR" "$REPORT_DIR" "$(dirname -- "$STATUS_FILE")" "$BACKUP_DIR" 2>/dev/null
}

# Python is optional. Debian sync -f is the safe fallback if it is unavailable.
fsync_path() {
    local path=$1 kind=$2
    if command -v python3 >/dev/null 2>&1; then
        if python3 - "$path" "$kind" >/dev/null 2>&1 <<'ONECLOUD_PY_FSYNC'
import os
import sys

flags = os.O_RDONLY
if sys.argv[2] == "directory":
    flags |= getattr(os, "O_DIRECTORY", 0)
fd = os.open(sys.argv[1], flags)
try:
    os.fsync(fd)
finally:
    os.close(fd)
ONECLOUD_PY_FSYNC
        then
            return 0
        fi
    fi
    command -v sync >/dev/null 2>&1 || return 1
    sync -f "$path" 2>/dev/null || sync 2>/dev/null || true
}

# Required durable flow: tmp -> fsync(file) -> rename -> fsync(directory).
atomic_write_json() {
    local target=$1 content=${2-} dir base tmp
    dir=$(dirname -- "$target")
    base=$(basename -- "$target")
    mkdir -p -- "$dir" 2>/dev/null || return 1
    tmp=$(mktemp "$dir/.${base}.tmp.XXXXXX") || return 1
    if ! printf '%s\n' "$content" > "$tmp" || ! fsync_path "$tmp" file || ! mv -f -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        return 1
    fi
    if ! fsync_path "$dir" directory; then
        return 1
    fi
}

write_status_json() {
    atomic_write_json "$STATUS_FILE" "$1"
}

report_is_complete() {
    local file=$1
    [[ -r $file ]] || return 1
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$file" >/dev/null 2>&1 <<'ONECLOUD_PY_COMPLETE'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    document = json.load(handle)
raise SystemExit(0 if document.get("complete") is True else 1)
ONECLOUD_PY_COMPLETE
        return $?
    fi
    grep -Eq '"complete"[[:space:]]*:[[:space:]]*true' "$file"
}

incomplete_json() {
    local source_name=$1 report_id created_at boot_id version
    report_id=$(uuid_generate)
    created_at=$(timestamp_iso8601)
    boot_id=$(get_boot_id)
    version=$(get_software_version)
    printf '{\n  "report_id": "%s",\n  "created_at": "%s",\n  "boot_id": "%s",\n  "software_version": "%s",\n  "complete": false,\n  "overall_phase0_status": "INCOMPLETE",\n  "host_survey_status": "INCOMPLETE",\n  "printer_usb_status": "PENDING",\n  "incomplete_marker": true,\n  "recovered_from": "%s",\n  "items": []\n}' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" "$(json_escape "$boot_id")" \
        "$(json_escape "$version")" "$(json_escape "$source_name")"
}

# Preserve interrupted bytes as .partial, then replace the canonical file with
# a valid, explicitly non-passing marker.
mark_incomplete_report() {
    local source=$1 partial
    [[ -f $source ]] || return 0
    grep -Eq '"incomplete_marker"[[:space:]]*:[[:space:]]*true' "$source" && return 0
    partial="${source}.partial.$(date -u +%Y%m%dT%H%M%SZ)-${BASHPID:-$$}"
    cp -f -- "$source" "$partial" 2>/dev/null || true
    atomic_write_json "$source" "$(incomplete_json "$(basename -- "$source")")"
}

# Preserve orphan temp files and mark incomplete canonical reports. Complete
# reports are never modified.
recover_incomplete_reports() {
    [[ -n ${REPORT_DIR:-} && -d $REPORT_DIR ]] || return 0
    local temp report status=0 marker
    while IFS= read -r -d '' temp; do
        marker="$REPORT_DIR/recovered-$(uuid_generate).json"
        if atomic_write_json "$marker" "$(incomplete_json "$(basename -- "$temp")")"; then
            mv -f -- "$temp" "${temp}.orphan" 2>/dev/null || true
        else
            status=1
        fi
    done < <(find "$REPORT_DIR" -maxdepth 1 -type f -name '*.tmp.*' -print0 2>/dev/null)
    for report in "$REPORT_DIR"/*.json; do
        [[ -f $report ]] || continue
        report_is_complete "$report" || mark_incomplete_report "$report" || status=1
    done
    return "$status"
}