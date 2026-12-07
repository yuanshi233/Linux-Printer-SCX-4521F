#!/usr/bin/env bash
# Read-only host survey. Never invokes print, scan, or ADF commands.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ONECLOUD_PROJECT_ROOT=${ONECLOUD_PROJECT_ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

write_report_item() {
    local items=$1 id=$2 label=$3 status=$4 detail_json=$5
    validate_state "$status" || return 1
    printf '{"id":"%s","label":"%s","status":"%s","detail":%s}\n' \
        "$(json_escape "$id")" "$(json_escape "$label")" \
        "$(json_escape "$status")" "$detail_json" >> "$items"
}

# Serialize the byte stream before Bash command substitution can discard NULs.
run_read() {
    local items=$1 id=$2 label=$3
    shift 3
    local status=FAIL detail_json rc=0
    if detail_json=$("$@" 2>&1 | python3 -I -c '
import json, sys
print(json.dumps(sys.stdin.buffer.read().rstrip(b"\n").decode("utf-8", errors="replace")))
'); then
        if [[ $detail_json != '""' ]]; then
            status=DETECTED
        else
            detail_json='"no-output"'
        fi
    else
        rc=$?
        if [[ -z $detail_json || $detail_json == '""' ]]; then
            detail_json="\"command failed (exit $rc)\""
        fi
    fi
    write_report_item "$items" "$id" "$label" "$status" "$detail_json"
}

first_available_command() {
    local candidate
    for candidate in "$@"; do
        if command -v "$candidate" >/dev/null 2>&1; then
            command -v "$candidate"
            return 0
        fi
    done
    return 1
}

network_interface_states() {
    local device name state
    for device in /sys/class/net/*; do
        [[ -e $device ]] || continue
        name=${device##*/}
        state=$(cat "$device/operstate" 2>/dev/null) || state=unknown
        printf '%s=%s; ' "$name" "$state"
    done
}

collect_host_items() {
    local items=$1 usb_root=$2 printer_usb_status=$3
    : > "$items"
    run_read "$items" cpu_arch CPU-architecture uname -m
    run_read "$items" cpu_model CPU-model awk -F': ' '/model name|Hardware|Model/ {print $2; exit}' /proc/cpuinfo
    run_read "$items" memory Memory awk '/MemTotal|MemAvailable/ {printf "%s %s; ", $1, $2}' /proc/meminfo
    run_read "$items" storage Storage df -h --output=source,size,avail,target /
    run_read "$items" usb_controllers USB-controllers find -H "$usb_root" -maxdepth 1 -type l -printf '%f '
    run_read "$items" usb_devices USB-devices find -L "$usb_root" -maxdepth 2 -name idVendor -printf '%h\n'
    if [[ $printer_usb_status == DETECTED ]]; then
        write_report_item "$items" usb_printer Printer-USB-ID-04e8:3419 DETECTED '"04e8:3419"'
    else
        write_report_item "$items" usb_printer Printer-USB-ID-04e8:3419 FAIL '"no-output"'
    fi
    run_read "$items" os_release OS-release grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
    run_read "$items" kernel Kernel uname -r
    run_read "$items" network_interfaces Network-interfaces network_interface_states
}

collect_service_items() {
    local items=$1
    run_read "$items" cups_installed CUPS-installed first_available_command cupsd lpstat
    run_read "$items" sane_installed SANE-installed first_available_command scanimage
    run_read "$items" avahi_installed Avahi-installed first_available_command avahi-daemon
    run_read "$items" cups_active CUPS-active systemctl is-active cups
    run_read "$items" saned_active saned-active systemctl is-active saned
    run_read "$items" avahi_active Avahi-active systemctl is-active avahi-daemon
    run_read "$items" airsaned_active AirSane-active systemctl is-active airsaned
    run_read "$items" saned_socket_active SANE-socket-active systemctl is-active saned.socket
}

main() (
    local dry_run=0
    [[ ${1:-} == --dry-run ]] && dry_run=1
    command -v python3 >/dev/null 2>&1 || { printf 'Python 3 is required for diagnostics\n' >&2; return 78; }
    load_config
    if (( dry_run == 0 )); then
        init_runtime_dirs || { printf 'Cannot create runtime directories\n' >&2; return 1; }
        command -v flock >/dev/null 2>&1 || { log_error 'flock is required for persistent diagnostics'; return 78; }
        local report_lock
        exec {report_lock}> "$REPORT_DIR/.diagnose.lock" || return 1
        flock -n -E 75 "$report_lock" || { log_warn 'Could not acquire the diagnostic report lock'; return 75; }
        recover_incomplete_reports || log_warn 'Some interrupted reports could not be recovered'
    fi

    local report_id created_at boot_id version work items complete
    local overall host_survey printer_usb_status report_json status_json report_file
    report_id=$(uuid_generate)
    created_at=$(timestamp_iso8601)
    boot_id=$(get_boot_id)
    version=$(get_software_version)
    work=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-diagnose.XXXXXX")
    trap 'rm -rf -- "$work"' EXIT

    local usb_root=${OCP_USB_SYSFS_ROOT:-${USB_SYSFS_ROOT:-/sys/bus/usb/devices}}
    printer_usb_status=PENDING
    if OCP_USB_SYSFS_ROOT="$usb_root" usb_target_present 04e8 3419; then
        printer_usb_status=DETECTED
    fi

    # Item-level failures are recorded, never allowed to abort the survey.
    collect_host_items "$work/items.ndjson" "$usb_root" "$printer_usb_status"
    collect_service_items "$work/items.ndjson"
    if [[ -s $work/items.ndjson ]]; then
        items=$(paste -sd, "$work/items.ndjson")
        complete=true
        if [[ $printer_usb_status == DETECTED ]]; then
            overall=COMPLETED
        else
            overall=COMPLETED_WITH_PENDING_ITEM
        fi
        host_survey=COMPLETED
    else
        items='{"id":"host-survey","status":"INCOMPLETE","detail":"no checks recorded"}'
        complete=false
        overall=INCOMPLETE
        host_survey=INCOMPLETE
    fi

    report_json=$(printf '{\n  "report_id": "%s",\n  "created_at": "%s",\n  "boot_id": "%s",\n  "software_version": "%s",\n  "complete": %s,\n  "overall_phase0_status": "%s",\n  "host_survey_status": "%s",\n  "printer_usb_status": "%s",\n  "safety": {\n    "AUTO_PRINT_TEST": %s,\n    "AUTO_SCAN_TEST": %s,\n    "AUTO_ADF_TEST": %s\n  },\n  "items": [%s]\n}' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" \
        "$(json_escape "$boot_id")" "$(json_escape "$version")" \
        "$complete" "$(json_escape "$overall")" "$(json_escape "$host_survey")" \
        "$(json_escape "$printer_usb_status")" "$AUTO_PRINT_TEST" "$AUTO_SCAN_TEST" \
        "$AUTO_ADF_TEST" "$items")

    if (( dry_run )); then
        if [[ -n ${ONECLOUD_DRY_RUN_REPORT:-} ]]; then
            atomic_write_json "$ONECLOUD_DRY_RUN_REPORT" "$report_json" || return 1
            printf 'REPORT=%s\n' "$ONECLOUD_DRY_RUN_REPORT"
        else
            printf '%s\n' "$report_json"
        fi
        printf 'STATUS=%s\n' "$overall"
        return 0
    fi

    report_file="$REPORT_DIR/phase0-${created_at//:/-}-${report_id}.json"
    if ! atomic_write_json "$report_file" "$report_json"; then
        log_error "Report generation failed; previous complete report is preserved"
        return 1
    fi
    status_json=$(printf '{\n  "report_id": "%s",\n  "generated_at": "%s",\n  "boot_id": "%s",\n  "software_version": "%s",\n  "overall_phase0_status": "%s",\n  "host_survey_status": "%s",\n  "printer_usb_status": "%s"\n}' \
        "$(json_escape "$report_id")" "$(json_escape "$created_at")" "$(json_escape "$boot_id")" \
        "$(json_escape "$version")" "$(json_escape "$overall")" \
        "$(json_escape "$host_survey")" "$(json_escape "$printer_usb_status")")
    if ! write_status_json "$status_json"; then
        log_error "Status write failed; report remains available"
        return 1
    fi
    printf 'REPORT=%s\n' "$report_file"
    printf 'STATUS=%s\n' "$overall"
)

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
