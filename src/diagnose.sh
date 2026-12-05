#!/usr/bin/env bash
# Read-only host survey. Never invokes print, scan, or ADF commands.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ONECLOUD_PROJECT_ROOT=${ONECLOUD_PROJECT_ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

run_read() {
    local id=$1
    local label=$2
    local command=$3
    local status=FAIL
    local detail=
    if detail=$(eval "$command" 2>&1) && [[ -n $detail ]]; then
        status=DETECTED
    elif [[ -z $detail ]]; then
        detail=no-output
    fi
    printf '{"id":"%s","label":"%s","status":"%s","detail":"%s"}\n' \
        "$(json_escape "$id")" "$(json_escape "$label")" \
        "$status" "$(json_escape "$detail")" >> "$CURRENT_ITEMS"
}

collect_host_items() {
    local items=$1
    CURRENT_ITEMS=$items
    : > "$CURRENT_ITEMS"
    run_read cpu_arch CPU-architecture 'uname -m'
    run_read cpu_model CPU-model "awk -F': ' '/model name|Hardware|Model/ {print \$2; exit}' /proc/cpuinfo"
    run_read memory Memory "awk '/MemTotal|MemAvailable/ {printf \"%s %s; \", \$1, \$2}' /proc/meminfo"
    run_read storage Storage "df -h --output=source,size,avail,target / 2>/dev/null | tail -n +2"
    run_read usb_controllers USB-controllers "find /sys/bus/usb/devices -maxdepth 1 -type l -printf '%f ' 2>/dev/null"
    run_read usb_devices USB-devices "find /sys/bus/usb/devices -maxdepth 2 -name idVendor -printf '%h\n' 2>/dev/null"
    run_read usb_printer Printer-USB-ID-04e8:3419 "find /sys/bus/usb/devices -maxdepth 2 -type f -name idVendor -exec sh -c 'v=\$(cat \"\$1\"); p=\$(cat \"\${1%idVendor}idProduct\"); [ \"\$v:\$p\" = 04e8:3419 ] && echo \"\$v:\$p\"' _ {} \; 2>/dev/null"
    run_read os_release OS-release "grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release"
    run_read kernel Kernel 'uname -r'
    run_read network_interfaces Network-interfaces "for d in /sys/class/net/*; do n=\$(basename \"\$d\"); printf '%s=%s; ' \"\$n\" \"\$(cat \"\$d/operstate\")\"; done"
}

collect_service_items() {
    local items=$1
    CURRENT_ITEMS=$items
    run_read cups_installed CUPS-installed 'command -v cupsd || command -v lpstat || true'
    run_read sane_installed SANE-installed 'command -v scanimage || true'
    run_read avahi_installed Avahi-installed 'command -v avahi-daemon || true'
    run_read cups_active CUPS-active 'systemctl is-active cups 2>/dev/null'
    run_read saned_active saned-active 'systemctl is-active saned 2>/dev/null'
    run_read avahi_active Avahi-active 'systemctl is-active avahi-daemon 2>/dev/null'
}

detect_printer_usb() {
    local output
    output=$(find /sys/bus/usb/devices -maxdepth 2 -type f -name idVendor -exec sh -c 'v=$(cat "$1"); p=$(cat "${1%idVendor}idProduct"); [ "$v:$p" = 04e8:3419 ] && echo "$v:$p"' _ {} \; 2>/dev/null | head -n1)
    if [[ -n $output ]]; then
        printf 'DETECTED\n'
    else
        printf 'PENDING\n'
    fi
}

main() {
    local dry_run=0
    [[ ${1:-} == --dry-run ]] && dry_run=1
    load_config
    if (( dry_run == 0 )); then
        init_runtime_dirs || { printf 'Cannot create runtime directories\n' >&2; return 1; }
        recover_incomplete_reports || true
    fi

    local report_id created_at boot_id version work items complete
    local overall host_survey printer_usb_status report_json status_json report_file
    report_id=$(uuid_generate)
    created_at=$(timestamp_iso8601)
    boot_id=$(get_boot_id)
    version=$(get_software_version)
    work=$(mktemp -d "${TMPDIR:-/tmp}/onecloud-diagnose.XXXXXX")
    trap 'rm -rf -- "$work"' RETURN

    # Item-level failures are recorded, never allowed to abort the survey.
    collect_host_items "$work/items.ndjson" || true
    collect_service_items "$work/items.ndjson" || true
    detect_printer_usb > "$work/printer-usb.txt" 2>/dev/null || true
    printer_usb_status=$(cat "$work/printer-usb.txt")
    [[ $printer_usb_status == DETECTED || $printer_usb_status == PENDING ]] || printer_usb_status=PENDING
    if [[ -s $work/items.ndjson ]]; then
        items=$(paste -sd, "$work/items.ndjson")
        complete=true
        overall=COMPLETED_WITH_PENDING_ITEM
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
        "$complete" "$overall" "$host_survey" "$printer_usb_status" \
        "$AUTO_PRINT_TEST" "$AUTO_SCAN_TEST" "$AUTO_ADF_TEST" "$items")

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
        "$(json_escape "$version")" "$overall" "$host_survey" "$printer_usb_status")
    if ! write_status_json "$status_json"; then
        log_error "Status write failed; report remains available"
        return 1
    fi
    printf 'REPORT=%s\n' "$report_file"
    printf 'STATUS=%s\n' "$overall"
}

main "$@"