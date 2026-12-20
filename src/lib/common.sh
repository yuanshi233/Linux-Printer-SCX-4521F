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
onecloud_root() {
    local root=${OCP_ROOT:-${ONECLOUD_ROOT:-/}}
    root=${root%/}
    [[ -n $root ]] || root=/
    printf '%s\n' "$root"
}

root_path() {
    local relative=${1#/} root
    root=$(onecloud_root)
    if [[ $root == / ]]; then
        printf '/%s\n' "$relative"
    else
        printf '%s/%s\n' "$root" "$relative"
    fi
}

config_override_path() {
    printf '%s\n' "${OCP_CONFIG_FILE:-${ONECLOUD_CONFIG:-${ONECLOUD_CONFIG_FILE:-}}}"
}

config_path() {
    local path
    path=$(config_override_path)
    if [[ -z $path ]]; then
        path=$(root_path /etc/onecloud-printer/onecloud-printer.conf)
    fi
    printf '%s\n' "$path"
}

config_key_allowed() {
    local key=$1 allowed
    for allowed in "${ONECLOUD_CONFIG_ALLOWED_KEYS[@]}"; do
        [[ $key == "$allowed" ]] && return 0
    done
    return 1
}

# Walk from the root with pinned directory descriptors. Validate and read the
# same regular file, and reject any replacement detected during the read.
# Writable path checks share this walk and allow missing descendants.
read_trusted_config() {
    python3 -I - "$1" "${2:-read}" <<'PY_CONFIG'
import os
import stat
import sys
from contextlib import ExitStack

path, operation = sys.argv[1:3]
uid = os.geteuid()
limit = 65536
writable = operation in ('writable-dir', 'writable-file')
kind = 'writable path' if writable else 'config file'


def identity(info):
    return (info.st_dev, info.st_ino, info.st_uid, info.st_mode,
            info.st_size, info.st_mtime_ns, info.st_ctime_ns)


try:
    parts = path.split('/')[1:]
    if not path.startswith('/') or any(p in ('', '.', '..') for p in parts):
        raise ValueError('expected an absolute path with no empty or dot components')
    with ExitStack() as stack:
        def open_fd(name, flags, parent=None):
            fd = os.open(name, flags | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=parent)
            stack.callback(os.close, fd)
            return fd

        flags = os.O_RDONLY | os.O_DIRECTORY
        directory = open_fd('/', flags)
        root_info = os.fstat(directory)
        if root_info.st_uid != 0 or root_info.st_mode & 0o022:
            raise ValueError('untrusted filesystem root')
        links = []
        directories = parts if operation == 'writable-dir' else parts[:-1]
        for index, part in enumerate(directories):
            parent = directory
            try:
                directory = open_fd(part, flags, parent)
            except FileNotFoundError:
                if operation == 'parents' or writable:
                    sys.exit(0)
                raise
            info = os.fstat(directory)
            sticky_tmp = (index == 0 and part == 'tmp' and info.st_uid == 0
                          and info.st_mode & stat.S_ISVTX)
            if info.st_uid not in (0, uid) or (info.st_mode & 0o022 and not sticky_tmp):
                raise ValueError('untrusted parent directory')
            links.append((parent, part, info.st_dev, info.st_ino))

        if operation in ('parents', 'writable-dir'):
            sys.exit(0)

        name = parts[-1]
        if operation == 'writable-file':
            try:
                info = os.stat(name, dir_fd=directory, follow_symlinks=False)
            except FileNotFoundError:
                sys.exit(0)
            if (not stat.S_ISREG(info.st_mode) or info.st_uid not in (0, uid)
                    or info.st_mode & 0o022):
                raise ValueError('untrusted writable file owner, type or mode')
            sys.exit(0)
        fd = open_fd(name, os.O_RDONLY | os.O_NONBLOCK, directory)
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or before.st_uid != uid or before.st_mode & 0o022:
            raise ValueError('untrusted config owner, type or mode')
        with os.fdopen(fd, 'rb', closefd=False) as stream:
            data = stream.read(limit + 1)
        current = os.stat(name, dir_fd=directory, follow_symlinks=False)
        if identity(before) != identity(os.fstat(fd)) or identity(before) != identity(current):
            raise ValueError('config changed during read')
        for parent, part, dev, ino in links:
            current = os.stat(part, dir_fd=parent, follow_symlinks=False)
            if (current.st_dev, current.st_ino) != (dev, ino):
                raise ValueError('parent directory changed during read')
        if len(data) > limit or b'\0' in data:
            raise ValueError('oversize config or NUL byte')
        data.decode('utf-8')
        sys.stdout.buffer.write(data + b'.')  # Preserve trailing newlines in Bash.
except (OSError, ValueError) as error:
    sys.exit(f'Refusing untrusted {kind}: {path}: {error}')
PY_CONFIG
}

validate_writable_path() {
    local key=$1 value=$2 prefix=${3%/} allowed=/var/lib/onecloud-printer
    local operation=writable-dir
    [[ $value == /* && ! $value =~ [[:cntrl:]] ]] || return 1
    case "$value/" in
        *//*|*/./*|*/../*) return 1 ;;
    esac
    case $key in
        LOG_DIR) allowed=/var/log/onecloud-printer ;;
        LOG_FILE) allowed=/var/log/onecloud-printer; operation=writable-file ;;
        STATUS_FILE) operation=writable-file ;;
    esac
    allowed="$prefix$allowed"
    [[ $value == "$allowed/"* || ( $key == LOG_DIR && $value == "$allowed" ) ]] || return 1

    # File values use the target namespace. Effective values already include the test root.
    if [[ -z $3 ]]; then
        value=$(root_path "$value")
    fi
    read_trusted_config "$value" "$operation"
}

validate_config_value() {
    local key=$1 value=$2
    case "$key" in
        AUTO_PRINT_TEST|AUTO_SCAN_TEST|AUTO_ADF_TEST)
            [[ $value == 0 || $value == 1 ]] ;;
        USB_WAIT_TIMEOUT)
            [[ $value =~ ^[0-9]{1,4}$ ]] && (( 10#$value <= 3600 )) ;;
        RETRY_MAX_ATTEMPTS)
            [[ $value =~ ^[0-9]{1,4}$ ]] && (( 10#$value >= 1 && 10#$value <= 60 )) ;;
        RETRY_BASE_DELAY_SECONDS|RETRY_MAX_DELAY_SECONDS)
            [[ $value =~ ^[0-9]{1,4}$ ]] && (( 10#$value <= 300 )) ;;
        LOG_DIR|REPORT_DIR|STATUS_FILE|BACKUP_DIR)
            validate_writable_path "$key" "$value" "${3-}" ;;
        SOFTWARE_VERSION)
            [[ -n $value && $value =~ ^[A-Za-z0-9._+-]+$ ]] ;;
        *) return 1 ;;
    esac
}

# Strict KEY=VALUE parser. No shell evaluation, command substitution, unknown
# keys, duplicates, or indirect variables are accepted.
parse_config_file() {
    local contents
    contents=$(read_trusted_config "$1") || return 1
    parse_config_contents "$1" "${contents%.}"
}

parse_config_contents() {
    local path=$1 contents=$2 line key value lineno=0
    local -A seen=()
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
        [[ -z ${seen[$key]+x} ]] || {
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
        case $key in
            USB_WAIT_TIMEOUT|RETRY_MAX_ATTEMPTS|RETRY_BASE_DELAY_SECONDS|RETRY_MAX_DELAY_SECONDS)
                value=$((10#$value)) ;;
        esac
        printf -v "$key" '%s' "$value"
        seen[$key]=1
    done <<< "$contents"
    return 0
}

# Precedence: built-in safe defaults < validated file < caller environment.
load_config() {
    local path key entry root
    root=$(onecloud_root)
    local -a overrides=()
    local -a keys=("${ONECLOUD_CONFIG_ALLOWED_KEYS[@]}")
    for key in "${keys[@]}"; do
        if [[ -v $key ]]; then overrides+=("$key=${!key}"); fi
    done
    config_defaults
    path=$(config_path)
    if [[ -e $path || -L $path || -n $(config_override_path) ]]; then
        parse_config_file "$path" || return 1

    fi
    for key in LOG_DIR REPORT_DIR STATUS_FILE BACKUP_DIR; do
        printf -v "$key" '%s' "$(root_path "${!key}")"
    done
    for entry in "${overrides[@]}"; do
        printf -v "${entry%%=*}" '%s' "${entry#*=}"
    done
    for key in "${keys[@]}"; do
        validate_config_value "$key" "${!key}" "$root" || {
            printf 'Invalid effective config: %s=%s\n' "$key" "${!key}" >&2
            return 1
        }
        case $key in
            USB_WAIT_TIMEOUT|RETRY_MAX_ATTEMPTS|RETRY_BASE_DELAY_SECONDS|RETRY_MAX_DELAY_SECONDS)
                printf -v "$key" '%s' "$((10#${!key}))" ;;
        esac
    done
    if (( RETRY_BASE_DELAY_SECONDS > RETRY_MAX_DELAY_SECONDS )); then
        printf 'Invalid retry delays: base exceeds maximum\n' >&2
        return 1
    fi
    return 0
}

load_service_config() {
    local component=$1
    if load_config; then
        select_log_file "$component"
        return 0
    fi
    LOG_FILE=$(root_path "/var/log/onecloud-printer/$component.log")
    SOFTWARE_VERSION=unknown
    write_status "$component" FAIL 'configuration rejected; no device operation started' || true
    return 78
}

write_status() {
    local component=$1 state=$2 detail=${3-} file report_id created_at boot_id version
    validate_state "$state" || return 2
    case $component in printer|scan) ;; *) return 2 ;; esac
    file=$(root_path "/var/lib/onecloud-printer/status.d/${component}.json")
    validate_writable_path STATUS_FILE "$file" "$(onecloud_root)" || return 1
    report_id=$(uuid_generate)
    created_at=$(timestamp_iso8601)
    boot_id=$(get_boot_id)
    version=$(get_software_version)
    log "$component $state: $detail" || true
    atomic_write_json "$file" "$(printf '{"report_id":"%s","created_at":"%s","boot_id":"%s","software_version":"%s","component":"%s","status":"%s","detail":"%s","complete":true}\n' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" \
        "$(json_escape "$boot_id")" "$(json_escape "$version")" \
        "$(json_escape "$component")" "$(json_escape "$state")" "$(json_escape "$detail")")"
}

select_log_file() {
    LOG_FILE="$LOG_DIR/$1.log"
}

log() {
    log_message INFO "$*"
}

usb_sysfs_root() {
    printf '%s\n' "${OCP_USB_SYSFS_ROOT:-${USB_SYSFS_ROOT:-/sys/bus/usb/devices}}"
}

# One matcher for the service checks and both operator tools. The services use
# sysfs-only so the retry deadline does not depend on an external process.
usb_target_probe() {
    local vid=${1:-04e8} pid=${2:-3419} mode=${3-operator} root
    local vendor product vendor_id product_id device found=1 source output line
    root=$(usb_sysfs_root)
    for vendor in "$root"/*/idVendor; do
        product=${vendor%/*}/idProduct
        [[ -r $vendor && -r $product ]] || continue
        vendor_id=$(<"$vendor") || continue
        product_id=$(<"$product") || continue
        vendor_id=${vendor_id%$'\r'}
        product_id=${product_id%$'\r'}
        if [[ ${vendor_id,,} == "${vid,,}" && ${product_id,,} == "${pid,,}" ]]; then
            [[ $mode != sysfs-only ]] || return 0
            device=${vendor%/*}
            printf 'sysfs\t%s\n' "${device##*/}"
            found=0
        fi
    done
    if (( found == 0 )); then return 0; fi
    [[ $mode != sysfs-only ]] || return 1

    if [[ -n ${USB_LSUSB_SNAPSHOT:-} && -r $USB_LSUSB_SNAPSHOT ]]; then
        output=$(<"$USB_LSUSB_SNAPSHOT") || return 1
        source=lsusb-snapshot
    elif command -v lsusb >/dev/null 2>&1; then
        output=$(lsusb 2>/dev/null) || return 1
        source=lsusb
    else
        return 1
    fi
    while IFS= read -r line; do
        if [[ ${line,,} =~ (^|[[:space:]])id[[:space:]]+${vid,,}:${pid,,}([[:space:]]|$) ]]; then
            printf '%s\t%s\n' "$source" "$line"
            found=0
        fi
    done <<< "$output"
    return "$found"
}

usb_target_present() {
    usb_target_probe "${1:-04e8}" "${2:-3419}" sysfs-only >/dev/null
}

wait_for_usb() {
    local vid=${1:-04e8} pid=${2:-3419}
    local attempt deadline=$((SECONDS + USB_WAIT_TIMEOUT))
    local delay=$RETRY_BASE_DELAY_SECONDS remaining interval
    for (( attempt=1; attempt<=RETRY_MAX_ATTEMPTS; attempt++ )); do
        if usb_target_present "$vid" "$pid"; then
            log "USB ${vid}:${pid} detected on attempt ${attempt}/${RETRY_MAX_ATTEMPTS}" || true
            return 0
        fi
        remaining=$((deadline - SECONDS))
        (( attempt < RETRY_MAX_ATTEMPTS && remaining > 0 )) || break
        interval=$((delay < remaining ? delay : remaining))
        if (( interval > 0 )); then sleep "$interval" || return 1; fi
        (( SECONDS < deadline )) || break
        delay=$((delay * 2))
        if (( delay > RETRY_MAX_DELAY_SECONDS )); then delay=$RETRY_MAX_DELAY_SECONDS; fi
    done
    log "USB ${vid}:${pid} unavailable after ${attempt} attempt(s)" || true
    return 1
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
    local value=${1-} code escape control
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//$'\n'/\\n}
    value=${value//$'\r'/\\r}
    value=${value//$'\t'/\\t}
    value=${value//$'\b'/\\b}
    value=${value//$'\f'/\\f}
    for (( code=1; code<32; code++ )); do
        printf -v escape '\\u%04x' "$code"
        printf -v control '%b' "$escape"
        value=${value//"$control"/"$escape"}
    done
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
    local line target
    line="$(timestamp_iso8601) [$1] ${*:2}"
    target=${LOG_FILE:-}
    if [[ ${ONECLOUD_LOG_TO_FILE:-1} == 1 && -n $target ]] &&
        validate_writable_path LOG_FILE "$target" "$(onecloud_root)"; then
        mkdir -p -- "$(dirname -- "$target")" 2>/dev/null || true
        printf '%s\n' "$line" >> "$target" 2>/dev/null || true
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
        python3 -I - "$path" "$kind" >/dev/null 2>&1 <<'ONECLOUD_PY_FSYNC'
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
    else
        sync -f "$path" 2>/dev/null
    fi
}

# Required durable flow: tmp -> fsync(file) -> rename -> fsync(directory).
atomic_write_json() {
    local target=$1 content=${2-} dir base tmp
    dir=$(dirname -- "$target")
    base=$(basename -- "$target")
    mkdir -p -- "$dir" 2>/dev/null || return 1
    tmp=$(mktemp "$dir/.${base}.tmp.XXXXXX") || return 1
    if ! printf '%s\n' "$content" > "$tmp" || ! fsync_path "$tmp" file || ! mv -fT -- "$tmp" "$target"; then
        rm -f -- "$tmp"
        return 1
    fi
    if ! fsync_path "$dir" directory; then
        return 1
    fi
}

# Phase 0 summary states describe survey completion, not item test results.
phase0_status_fields() {
    case "$1:$2:$3" in
        COMPLETED:COMPLETED:DETECTED | COMPLETED_WITH_PENDING_ITEM:COMPLETED:PENDING | \
        INCOMPLETE:INCOMPLETE:PENDING | INCOMPLETE:INCOMPLETE:DETECTED) ;;
        *) printf 'Invalid Phase 0 summary states: %s / %s / %s\n' "$1" "$2" "$3" >&2; return 2 ;;
    esac
    printf '"overall_phase0_status": "%s",\n  "host_survey_status": "%s",\n  "printer_usb_status": "%s"' "$1" "$2" "$3"
}

write_phase0_status() {
    local report_id=$1 created_at=$2 boot_id=$3 version=$4 states
    shift 4
    states=$(phase0_status_fields "$@") || return 2
    atomic_write_json "$STATUS_FILE" "$(printf '{"report_id":"%s","generated_at":"%s","boot_id":"%s","software_version":"%s",%s}' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" \
        "$(json_escape "$boot_id")" "$(json_escape "$version")" "$states")"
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
    local source_name=$1 report_id created_at boot_id version states
    states=$(phase0_status_fields INCOMPLETE INCOMPLETE PENDING) || return 2
    report_id=$(uuid_generate)
    created_at=$(timestamp_iso8601)
    boot_id=$(get_boot_id)
    version=$(get_software_version)
    printf '{\n  "report_id": "%s",\n  "created_at": "%s",\n  "boot_id": "%s",\n  "software_version": "%s",\n  "complete": false,\n  %s,\n  "incomplete_marker": true,\n  "recovered_from": "%s",\n  "items": []\n}' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" "$(json_escape "$boot_id")" \
        "$(json_escape "$version")" "$states" "$(json_escape "$source_name")"
}

# Preserve interrupted bytes as .partial, then replace the canonical file with
# a valid, explicitly non-passing marker.
mark_incomplete_report() {
    local source=$1 partial
    [[ -f $source ]] || return 0
    grep -Eq '"incomplete_marker"[[:space:]]*:[[:space:]]*true' "$source" && return 0
    partial="${source}.partial.$(date -u +%Y%m%dT%H%M%SZ)-${BASHPID:-$$}"
    cp -- "$source" "$partial" && fsync_path "$partial" file || return 1
    atomic_write_json "$source" "$(incomplete_json "$(basename -- "$source")")"
}

# Preserve orphan temp files and mark incomplete canonical reports. Complete
# reports are never modified.
recover_incomplete_reports() {
    [[ -n ${REPORT_DIR:-} && -d $REPORT_DIR ]] || return 0
    local temp report status=0 marker name
    for temp in "$REPORT_DIR"/.phase0-*.json.tmp.* "$REPORT_DIR"/.phase0.tmp.*; do
        [[ -f $temp && ! -L $temp && $temp != *.orphan ]] || continue
        name=${temp##*/}
        marker="$REPORT_DIR/recovered-${name#.}.json"
        if atomic_write_json "$marker" "$(incomplete_json "$name")"; then
            mv -T -- "$temp" "${temp}.orphan" && fsync_path "$REPORT_DIR" directory || status=1
        else
            status=1
        fi
    done
    for report in "$REPORT_DIR"/phase0-*.json; do
        [[ -f $report && ! -L $report ]] || continue
        report_is_complete "$report" || mark_incomplete_report "$report" || status=1
    done
    return "$status"
}
