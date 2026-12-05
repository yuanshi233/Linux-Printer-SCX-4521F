#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

ROOT_PREFIX="${OCP_ROOT:-/}"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd)
SKIP_SYSTEMD=${OCP_SKIP_SYSTEMD:-0}

ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"
root_path() {
    local relative=${1#/}
    if [[ "$ROOT_PREFIX" == "/" ]]; then printf '/%s\n' "$relative"; else printf '%s/%s\n' "$ROOT_PREFIX" "$relative"; fi
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

for required in \
    "$SCRIPT_DIR/onecloud-printer.service" \
    "$SCRIPT_DIR/onecloud-scan.service" \
    "$SCRIPT_DIR/onecloud-diagnose.service" \
    "$SCRIPT_DIR/99-onecloud-printer.rules" \
    "$SCRIPT_DIR/logrotate.conf" \
    "$SCRIPT_DIR/backup.sh" \
    "$PROJECT_ROOT/src/service-printer.sh" \
    "$PROJECT_ROOT/src/service-scan.sh"; do
    [[ -f "$required" ]] || die "required project file missing: $required"
done

BACKUP_SCRIPT="$SCRIPT_DIR/backup.sh"
INSTALL_ROOT=$(root_path /)
[[ "$INSTALL_ROOT" == "/" ]] || mkdir -p "$INSTALL_ROOT"

PREINSTALL_BACKUP=$(
    bash "$BACKUP_SCRIPT" --root "$ROOT_PREFIX" --label pre-install \
        --path etc/onecloud-printer \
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
chmod 0750 "$CONFIG_DIR" "$LOG_DIR" "$STATE_DIR"
chmod 0755 "$LIB_DIR"

install -m 0755 "$PROJECT_ROOT/src/service-printer.sh" "$LIB_DIR/service-printer.sh"
install -m 0755 "$PROJECT_ROOT/src/service-scan.sh" "$LIB_DIR/service-scan.sh"
install -m 0755 "$SCRIPT_DIR/backup.sh" "$LIB_DIR/backup.sh"
install -m 0755 "$SCRIPT_DIR/restore.sh" "$LIB_DIR/restore.sh"

DIAGNOSE_SOURCE=""
if [[ -f "$PROJECT_ROOT/src/service-diagnose.sh" ]]; then
    DIAGNOSE_SOURCE="$PROJECT_ROOT/src/service-diagnose.sh"
elif [[ -f "$PROJECT_ROOT/src/diagnose.sh" ]]; then
    DIAGNOSE_SOURCE="$PROJECT_ROOT/src/diagnose.sh"
fi
if [[ -n "$DIAGNOSE_SOURCE" ]]; then
    install -m 0755 "$DIAGNOSE_SOURCE" "$LIB_DIR/service-diagnose.sh"
else
    printf '%s\n' '#!/usr/bin/env bash' > "$LIB_DIR/service-diagnose.sh"
    printf '%s\n' 'set -Eeuo pipefail' >> "$LIB_DIR/service-diagnose.sh"
    printf '%s\n' 'printf "%s DIAGNOSE FAIL reason=implementation_missing\n" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >&2' >> "$LIB_DIR/service-diagnose.sh"
    printf '%s\n' 'exit 1' >> "$LIB_DIR/service-diagnose.sh"
    chmod 0755 "$LIB_DIR/service-diagnose.sh"
    log "diagnose implementation not present; installed fail-closed stub"
fi

install -m 0644 "$SCRIPT_DIR/onecloud-printer.service" "$UNIT_DIR/onecloud-printer.service"
install -m 0644 "$SCRIPT_DIR/onecloud-scan.service" "$UNIT_DIR/onecloud-scan.service"
install -m 0644 "$SCRIPT_DIR/onecloud-diagnose.service" "$UNIT_DIR/onecloud-diagnose.service"
install -m 0644 "$SCRIPT_DIR/99-onecloud-printer.rules" "$UDEV_DIR/99-onecloud-printer.rules"
install -m 0644 "$SCRIPT_DIR/logrotate.conf" "$LOGROTATE_DIR/onecloud-printer"

CONFIG_FILE="$CONFIG_DIR/config"
if [[ ! -f "$CONFIG_FILE" ]]; then
    config_tmp="$CONFIG_FILE.tmp.$$"
    cat > "$config_tmp" <<'EOF'
# OneCloud Printer safe defaults. Unattended tests are always disabled.
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
USB_WAIT_TIMEOUT=180
USB_POLL_MAX=5
EOF
    chmod 0640 "$config_tmp"
    mv -- "$config_tmp" "$CONFIG_FILE"
else
    log "preserving existing config: $CONFIG_FILE"
fi

if [[ "$ROOT_PREFIX" != "/" || "$SKIP_SYSTEMD" == "1" ]]; then
    log "systemctl/udevadm skipped for non-live or OCP_SKIP_SYSTEMD=1 test environment"
else
    command -v systemctl >/dev/null 2>&1 || die "systemctl is required on the live target"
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
