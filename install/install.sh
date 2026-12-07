#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd)
# shellcheck source=../src/lib/common.sh
. "$PROJECT_ROOT/src/lib/common.sh"
ROOT_PREFIX=$(onecloud_root)
SKIP_SYSTEMD=${OCP_SKIP_SYSTEMD:-0}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

for required in \
    "$SCRIPT_DIR/onecloud-printer.service" \
    "$SCRIPT_DIR/onecloud-scan.service" \
    "$SCRIPT_DIR/onecloud-diagnose.service" \
    "$SCRIPT_DIR/99-onecloud-printer.rules" \
    "$SCRIPT_DIR/logrotate.conf" \
    "$SCRIPT_DIR/backup.sh" \
    "$SCRIPT_DIR/restore.sh" \
    "$PROJECT_ROOT/src/service-printer.sh" \
    "$PROJECT_ROOT/src/service-scan.sh" \
    "$PROJECT_ROOT/src/diagnose.sh" \
    "$PROJECT_ROOT/src/lib/common.sh" \
    "$PROJECT_ROOT/src/build-detect.sh" \
    "$PROJECT_ROOT/src/print/usb-detect.sh" \
    "$PROJECT_ROOT/src/print/cups-status.sh" \
    "$PROJECT_ROOT/src/print/cups-setup.sh" \
    "$PROJECT_ROOT/src/print/print-test.sh" \
    "$PROJECT_ROOT/src/scan/usb-detect.sh" \
    "$PROJECT_ROOT/src/scan/sane-detect.sh" \
    "$PROJECT_ROOT/src/scan/scan-common.sh" \
    "$PROJECT_ROOT/src/scan/scan-flat.sh" \
    "$PROJECT_ROOT/src/scan/scan-adf.sh" \
    "$PROJECT_ROOT/src/scan/pdf-merge.sh" \
    "$PROJECT_ROOT/src/scan/airsane-status.sh" \
    "$PROJECT_ROOT/src/network/ipp-status.sh" \
    "$PROJECT_ROOT/src/network/avahi-status.sh" \
    "$PROJECT_ROOT/src/network/client-acceptance.sh" \
    "$PROJECT_ROOT/config/onecloud-printer.conf"; do
    [[ -f "$required" ]] || die "required project file missing: $required"
done

if [[ "$ROOT_PREFIX" == / && "$SKIP_SYSTEMD" != 1 ]]; then
    command -v systemctl >/dev/null 2>&1 || die "systemctl is required on the live target"
fi
command -v python3 >/dev/null 2>&1 || die "Python 3 is required for secure configuration reads"
CONFIG_FILE=$(root_path /etc/onecloud-printer/onecloud-printer.conf)
read_trusted_config "$CONFIG_FILE" parents || die "unsafe configuration directory"
config_source=$(config_override_path)
config_snapshot=
if [[ -n $config_source && $config_source != "$CONFIG_FILE" ]]; then
    config_snapshot=$(read_trusted_config "$config_source") || die "cannot import configuration"
    (parse_config_contents "$config_source" "${config_snapshot%.}") || die "invalid import configuration"
fi
if [[ -e $CONFIG_FILE || -L $CONFIG_FILE ]]; then
    deployed_snapshot=$(read_trusted_config "$CONFIG_FILE") || die "cannot validate deployed configuration"
    (parse_config_contents "$CONFIG_FILE" "${deployed_snapshot%.}") || die "invalid deployed configuration"
    [[ -z $config_snapshot || $config_snapshot == "$deployed_snapshot" ]] || die "import differs from existing configuration: $CONFIG_FILE"
fi

BACKUP_SCRIPT="$SCRIPT_DIR/backup.sh"
INSTALL_ROOT=$(root_path /)
[[ "$INSTALL_ROOT" == "/" ]] || mkdir -p "$INSTALL_ROOT"

PREINSTALL_BACKUP=$(
    bash "$BACKUP_SCRIPT" --root "$ROOT_PREFIX" --label pre-install \
        --path etc/onecloud-printer/onecloud-printer.conf \
        --path etc/systemd/system/onecloud-printer.service \
        --path etc/systemd/system/onecloud-scan.service \
        --path etc/systemd/system/onecloud-diagnose.service \
        --path etc/udev/rules.d/99-onecloud-printer.rules \
        --path etc/logrotate.d/onecloud-printer \
        --path usr/local/lib/onecloud-printer
)
log "pre-install backup: $PREINSTALL_BACKUP"

LIB_DIR=$(root_path /usr/local/lib/onecloud-printer)
UNIT_DIR=$(root_path /etc/systemd/system)
UDEV_DIR=$(root_path /etc/udev/rules.d)
LOGROTATE_DIR=$(root_path /etc/logrotate.d)
CONFIG_DIR=$(root_path /etc/onecloud-printer)
LOG_DIR=$(root_path /var/log/onecloud-printer)
STATE_DIR=$(root_path /var/lib/onecloud-printer)
REPORT_DIR="$STATE_DIR/reports"

mkdir -p "$LIB_DIR" "$UNIT_DIR" "$UDEV_DIR" "$LOGROTATE_DIR" "$CONFIG_DIR" "$LOG_DIR" "$REPORT_DIR" "$STATE_DIR/backup" "$STATE_DIR/status.d"
read_trusted_config "$CONFIG_FILE" parents || die "unsafe configuration directory"
chmod 0750 "$CONFIG_DIR" "$LOG_DIR" "$STATE_DIR"
chmod 0755 "$LIB_DIR"

mkdir -p "$LIB_DIR/lib" "$LIB_DIR/print" "$LIB_DIR/scan" "$LIB_DIR/network"
install -T -m 0755 "$PROJECT_ROOT/src/service-printer.sh" "$LIB_DIR/service-printer.sh"
install -T -m 0755 "$PROJECT_ROOT/src/service-scan.sh" "$LIB_DIR/service-scan.sh"
install -T -m 0644 "$PROJECT_ROOT/src/lib/common.sh" "$LIB_DIR/lib/common.sh"
install -T -m 0755 "$PROJECT_ROOT/src/build-detect.sh" "$LIB_DIR/build-detect.sh"
for tool in usb-detect.sh cups-status.sh cups-setup.sh print-test.sh; do
    install -T -m 0755 "$PROJECT_ROOT/src/print/$tool" "$LIB_DIR/print/$tool"
done
install -T -m 0644 "$PROJECT_ROOT/src/scan/scan-common.sh" "$LIB_DIR/scan/scan-common.sh"
for tool in usb-detect.sh sane-detect.sh scan-flat.sh scan-adf.sh pdf-merge.sh airsane-status.sh; do
    install -T -m 0755 "$PROJECT_ROOT/src/scan/$tool" "$LIB_DIR/scan/$tool"
done
for tool in ipp-status.sh avahi-status.sh client-acceptance.sh; do
    install -T -m 0755 "$PROJECT_ROOT/src/network/$tool" "$LIB_DIR/network/$tool"
done
install -T -m 0755 "$SCRIPT_DIR/backup.sh" "$LIB_DIR/backup.sh"
install -T -m 0755 "$SCRIPT_DIR/restore.sh" "$LIB_DIR/restore.sh"

install -T -m 0755 "$PROJECT_ROOT/src/diagnose.sh" "$LIB_DIR/service-diagnose.sh"

install -T -m 0644 "$SCRIPT_DIR/onecloud-printer.service" "$UNIT_DIR/onecloud-printer.service"
install -T -m 0644 "$SCRIPT_DIR/onecloud-scan.service" "$UNIT_DIR/onecloud-scan.service"
install -T -m 0644 "$SCRIPT_DIR/onecloud-diagnose.service" "$UNIT_DIR/onecloud-diagnose.service"
install -T -m 0644 "$SCRIPT_DIR/99-onecloud-printer.rules" "$UDEV_DIR/99-onecloud-printer.rules"
install -T -m 0644 "$SCRIPT_DIR/logrotate.conf" "$LOGROTATE_DIR/onecloud-printer"

if [[ ! -e $CONFIG_FILE && ! -L $CONFIG_FILE ]]; then
    temporary_config=$(mktemp "$CONFIG_DIR/.config.XXXXXX")
    trap 'rm -f -- "$temporary_config"' EXIT
    if [[ -n $config_snapshot ]]; then
        printf '%s' "${config_snapshot%.}" > "$temporary_config"
    else
        cat -- "$PROJECT_ROOT/config/onecloud-printer.conf" > "$temporary_config"
    fi
    chmod 0640 "$temporary_config"
    ln -T -- "$temporary_config" "$CONFIG_FILE" || die "configuration appeared during install: $CONFIG_FILE"
    rm -f -- "$temporary_config"
    trap - EXIT
else
    log "preserving existing config: $CONFIG_FILE"
fi

if [[ "$ROOT_PREFIX" != "/" || "$SKIP_SYSTEMD" == "1" ]]; then
    log "systemctl/udevadm skipped for non-live or OCP_SKIP_SYSTEMD=1 test environment"
else
    systemctl daemon-reload
    systemctl enable onecloud-printer.service onecloud-scan.service onecloud-diagnose.service
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules
        udevadm trigger --subsystem-match=usb --action=add
    fi
fi

{
    printf 'installed_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'project_root=%s\n' "$PROJECT_ROOT"
    printf 'target_root=%s\n' "$ROOT_PREFIX"
    printf 'preinstall_backup=%s\n' "$PREINSTALL_BACKUP"
    printf 'packages_installed=NO\n'
    printf 'services=onecloud-printer.service,onecloud-scan.service,onecloud-diagnose.service\n'
} > "$STATE_DIR/install-state.txt"

log "install complete; no CUPS/SANE/Avahi package or driver was installed"
log "no print, scan, or ADF operation was started"
