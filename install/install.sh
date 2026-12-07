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

# shellcheck source=project-files.sh
. "$SCRIPT_DIR/project-files.sh"
CONFIG_TEMPLATE="$PROJECT_ROOT/config/onecloud-printer.conf"
[[ -f $CONFIG_TEMPLATE ]] || die "required project file missing: $CONFIG_TEMPLATE"
backup_paths=(--path etc/onecloud-printer/onecloud-printer.conf)
for entry in "${PROJECT_FILES[@]}"; do
    read -r _ source target <<< "$entry"
    [[ -f $PROJECT_ROOT/$source ]] || die "required project file missing: $PROJECT_ROOT/$source"
    destination=$(root_path "$target")
    [[ ! -e $destination || -f $destination ]] && [[ ! -L $destination ]] || die "managed path is not a regular file: $destination"
    backup_paths+=(--path "$target")
done

if [[ "$ROOT_PREFIX" == / && "$SKIP_SYSTEMD" != 1 ]]; then
    command -v systemctl >/dev/null 2>&1 || die "systemctl is required on the live target"
fi
command -v python3 >/dev/null 2>&1 || die "Python 3 is required for secure configuration reads"
command -v flock >/dev/null 2>&1 || die "flock is required for persistent diagnostics"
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
    bash "$BACKUP_SCRIPT" --root "$ROOT_PREFIX" --label pre-install "${backup_paths[@]}"
)
log "pre-install backup: $PREINSTALL_BACKUP"

LIB_DIR=$(root_path /usr/local/lib/onecloud-printer)
CONFIG_DIR=$(root_path /etc/onecloud-printer)
LOG_DIR=$(root_path /var/log/onecloud-printer)
STATE_DIR=$(root_path /var/lib/onecloud-printer)
REPORT_DIR="$STATE_DIR/reports"

mkdir -p "$LIB_DIR" "$CONFIG_DIR" "$LOG_DIR" "$REPORT_DIR" "$STATE_DIR/backup" "$STATE_DIR/status.d"
read_trusted_config "$CONFIG_FILE" parents || die "unsafe configuration directory"
chmod 0750 "$CONFIG_DIR" "$LOG_DIR" "$STATE_DIR"
chmod 0755 "$LIB_DIR"

for entry in "${PROJECT_FILES[@]}"; do
    read -r mode source target <<< "$entry"
    install -DT -m "$mode" "$PROJECT_ROOT/$source" "$(root_path "$target")"
done

if [[ ! -e $CONFIG_FILE && ! -L $CONFIG_FILE ]]; then
    temporary_config=$(mktemp "$CONFIG_DIR/.config.XXXXXX")
    trap 'rm -f -- "$temporary_config"' EXIT
    if [[ -n $config_snapshot ]]; then
        printf '%s' "${config_snapshot%.}" > "$temporary_config"
    else
        cat -- "$CONFIG_TEMPLATE" > "$temporary_config"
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
    systemctl enable "${PROJECT_UNITS[@]}"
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
