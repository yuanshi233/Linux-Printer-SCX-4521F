#!/usr/bin/env bash
# Shared, dependency-light primitives for OneCloud Printer scripts.

ONECLOUD_DIAGNOSTIC_STATES=(
    NOT_TESTED DETECTED PASS FAIL SKIPPED SIMULATED INCOMPLETE
)

ONECLOUD_CONFIG_ALLOWED_KEYS=(
    AUTO_PRINT_TEST AUTO_SCAN_TEST AUTO_ADF_TEST USB_WAIT_TIMEOUT
    RETRY_MAX_ATTEMPTS RETRY_BASE_DELAY_SECONDS RETRY_MAX_DELAY_SECONDS
    LOG_DIR REPORT_DIR STATUS_FILE BACKUP_DIR SOFTWARE_VERSION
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

# One deployed path only. ONECLOUD_CONFIG is a test/development override.
config_path() {
    printf '%s\n' "${ONECLOUD_CONFIG:-/etc/onecloud-printer/onecloud-printer.conf}"
}

config_key_allowed() {
    local key=$1 allowed
    for allowed in "${ONECLOUD_CONFIG_ALLOWED_KEYS[@]}"; do
        [[ $key == "$allowed" ]] && return 0
    done
    return 1
}

config_is_trusted_root_scope() {
    local path=$1
    (( EUID == 0 )) || return 0
    [[ ! -L $path ]] || return 1
    [[ $(stat -c '%u' -- "$path") == 0 ]] || return 1
    local mode
    mode=$(stat -c '%a' -- "$path")
    (( (8#$mode & 8#022) == 0 )) || return 1
    return 0
}

validate_config_value() {
    local key=$1 value=$2
    case "$key" in
        AUTO_PRINT_TEST|AUTO_SCAN_TEST|AUTO_ADF_TEST)
            [[ $value == 0 || $value == 1 ]] ;;
        USB_WAIT_TIMEOUT)
            [[ $value =~ ^[0-9]+$ ]] && (( 10#$value <= 3600 )) ;;
        RETRY_MAX_ATTEMPTS)
            [[ $value =~ ^[0-9]+$ ]] && (( 10#$value >= 1 && 10#$value <= 60 )) ;;
        RETRY_BASE_DELAY_SECONDS|RETRY_MAX_DELAY_SECONDS)
            [[ $value =~ ^[0-9]+$ ]] && (( 10#$value <= 300 )) ;;
        LOG_DIR|REPORT_DIR|STATUS_FILE|BACKUP_DIR)
            [[ $value == /* && $value != *$'\n'* && $value != *'..'* ]] ;;
        SOFTWARE_VERSION)
            [[ -n $value && $value =~ ^[A-Za-z0-9._+-]+$ ]] ;;
        *) return 1 ;;
    esac
}

# Strict KEY=VALUE parser. No shell evaluation, command substitution, unknown
# keys, duplicates, or indirect variables are accepted.
parse_config_file() {
    local path=$1 line key value lineno=0 seen
    declare -gA ONECLOUD_CONFIG_SEEN=()
    [[ -f $path ]] || { printf 'Config file not found: %s\n' "$path" >&2; return 1; }
    config_is_trusted_root_scope "$path" || {
        printf 'Refusing untrusted config file: %s\n' "$path" >&2
        return 1
    }
    while IFS= read -r line || [[ -n $line ]]; do
        lineno=$((lineno + 1))
        line=${line%$'\r'}
        [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
        [[ $line =~ ^([A-Z][A-Z0-9_]*)=(.*)$ ]] || {
            printf 'Invalid config syntax at %s:%s\n' "$path" "$lineno" >&2
            return 1
        }
        key=${BASH_REMATCH[1]}
        value=${BASH_REMATCH[2]}
        config_key_allowed "$key" || {
            printf 'Unknown config key at %s:%s: %s\n' "$path" "$lineno" "$key" >&2
            return 1
        }
        [[ -z ${ONECLOUD_CONFIG_SEEN[$key]+x} ]] || {
            printf 'Duplicate config key at %s:%s: %s\n' "$path" "$lineno" "$key" >&2
            return 1
        }
        if [[ $value =~ ^\"(.*)\"$ ]]; then
            value=${BASH_REMATCH[1]}
        elif [[ $value =~ ^\'(.*)\'$ ]]; then
            value=${BASH_REMATCH[1]}
        elif [[ $value =~ [[:space:]\;\|\&\$\`\(\)\<\>] ]]; then
            printf 'Illegal config value at %s:%s\n' "$path" "$lineno" >&2
            return 1
        fi
        validate_config_value "$key" "$value" || {
            printf 'Invalid value at %s:%s: %s=%s\n' "$path" "$lineno" "$key" "$value" >&2
            return 1
        }
        printf -v "$key" '%s' "$value"
        ONECLOUD_CONFIG_SEEN[$key]=1
    done < "$path"
    if [[ -n ${ONECLOUD_CONFIG_SEEN[RETRY_BASE_DELAY_SECONDS]+x} && -n ${ONECLOUD_CONFIG_SEEN[RETRY_MAX_DELAY_SECONDS]+x} ]]; then
        (( RETRY_BASE_DELAY_SECONDS <= RETRY_MAX_DELAY_SECONDS )) || {
            printf 'Invalid retry delays: base exceeds maximum\n' >&2
            return 1
        }
    fi
    return 0
}

validate_config() {
    local key
    for key in "${!ONECLOUD_CONFIG_SEEN[@]}"; do
        validate_config_value "$key" "${!key}" || return 1
    done
    return 0
}

# Precedence: built-in safe defaults < validated file < caller environment.
load_config() {
    local path key
    declare -gA ONECLOUD_CONFIG_SEEN=()
    declare -A overrides=()
    local keys=(
        AUTO_PRINT_TEST AUTO_SCAN_TEST AUTO_ADF_TEST USB_WAIT_TIMEOUT
        RETRY_MAX_ATTEMPTS RETRY_BASE_DELAY_SECONDS RETRY_MAX_DELAY_SECONDS
        LOG_DIR REPORT_DIR STATUS_FILE BACKUP_DIR SOFTWARE_VERSION
    )
    for key in "${keys[@]}"; do
        if [[ -v $key ]]; then overrides[$key]=${!key}; fi
    done
    config_defaults
    path=$(config_path)
    if [[ -f $path ]]; then
        parse_config_file "$path" || return 1
    elif [[ -n ${ONECLOUD_CONFIG:-} ]]; then
        printf 'Config file not found: %s\n' "$path" >&2
        return 1
    fi
    for key in "${!overrides[@]}"; do printf -v "$key" '%s' "${overrides[$key]}"; done
    for key in "${keys[@]}"; do
        validate_config_value "$key" "${!key}" || {
            printf 'Invalid effective config: %s=%s\n' "$key" "${!key}" >&2
            return 1
        }
    done
    if (( RETRY_BASE_DELAY_SECONDS > RETRY_MAX_DELAY_SECONDS )); then
        printf 'Invalid retry delays: base exceeds maximum\n' >&2
        return 1
    fi
    return 0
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
    elif [[ -n ${ONECLOUD_PROJECT_ROOT:-} && -r "$ONECLOUD_PROJECT_ROOT/VERSION" ]]; then
        head -n 1 "$ONECLOUD_PROJECT_ROOT/VERSION"
    elif [[ -n ${ONECLOUD_PROJECT_ROOT:-} ]] && command -v git >/dev/null 2>&1 && git -C "$ONECLOUD_PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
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