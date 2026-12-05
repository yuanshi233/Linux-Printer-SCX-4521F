#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

ROOT_PREFIX="${OCP_ROOT:-/}"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SKIP_SYSTEMD=${OCP_SKIP_SYSTEMD:-0}

ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"
root_path() {
    local relative=${1#/}
    if [[ "$ROOT_PREFIX" == "/" ]]; then printf '/%s\n' "$relative"; else printf '%s/%s\n' "$ROOT_PREFIX" "$relative"; fi
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

BACKUP_SCRIPT="$SCRIPT_DIR/backup.sh"
[[ -f "$BACKUP_SCRIPT" ]] || die "backup.sh not found next to uninstall.sh"

STATE_DIR=$(root_path /var/lib/onecloud-printer)
REPORT_DIR="$STATE_DIR/reports"
mkdir -p "$REPORT_DIR"

PREUNINSTALL_BACKUP=$(
    bash "$BACKUP_SCRIPT" --root "$ROOT_PREFIX" --label pre-uninstall \
        --path etc/onecloud-printer \
        --path etc/systemd/system/onecloud-printer.service \
        --path etc/systemd/system/onecloud-scan.service \
        --path etc/systemd/system/onecloud-diagnose.service \
        --path etc/udev/rules.d/99-onecloud-printer.rules \
        --path etc/logrotate.d/onecloud-printer \
        --path usr/local/lib/onecloud-printer
)
log "pre-uninstall backup: $PREUNINSTALL_BACKUP"

if [[ "$ROOT_PREFIX" != "/" || "$SKIP_SYSTEMD" == "1" ]]; then
    log "systemctl/udevadm skipped for non-live or OCP_SKIP_SYSTEMD=1 test environment"
else
    if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now onecloud-diagnose.service onecloud-scan.service onecloud-printer.service 2>/dev/null || true
    fi
fi

removed=()
for relative in \
    etc/systemd/system/onecloud-printer.service \
    etc/systemd/system/onecloud-scan.service \
    etc/systemd/system/onecloud-diagnose.service \
    etc/udev/rules.d/99-onecloud-printer.rules \
    etc/logrotate.d/onecloud-printer; do
    path=$(root_path "$relative")
    if [[ -e "$path" || -L "$path" ]]; then
        rm -f -- "$path"
        removed+=("$relative")
    fi
done

LIB_DIR=$(root_path /usr/local/lib/onecloud-printer)
case "$LIB_DIR" in
    */usr/local/lib/onecloud-printer)
        if [[ -d "$LIB_DIR" ]]; then
            rm -rf -- "$LIB_DIR"
            removed+=("usr/local/lib/onecloud-printer")
        fi
        ;;
    *) die "refusing unsafe library path: $LIB_DIR" ;;
esac

if [[ "$ROOT_PREFIX" == "/" && "$SKIP_SYSTEMD" != "1" ]]; then
    command -v systemctl >/dev/null 2>&1 && systemctl daemon-reload || true
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules || true
    fi
fi

stamp=$(date -u +%Y%m%dT%H%M%SZ)
uninstall_report="$REPORT_DIR/uninstall-$stamp.txt"
restore_report="$REPORT_DIR/restore-guidance-$stamp.txt"
tmp_uninstall="$uninstall_report.tmp.$$"
tmp_restore="$restore_report.tmp.$$"

{
    printf 'report_type=UNINSTALL\n'
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'target_root=%s\n' "$ROOT_PREFIX"
    printf 'preuninstall_backup=%s\n' "$PREUNINSTALL_BACKUP"
    printf 'removed_project_paths=%s\n' "${removed[*]:-none}"
    printf 'preserved=%s\n' '/etc/onecloud-printer,/var/log/onecloud-printer,/var/lib/onecloud-printer'
    printf 'system_packages_removed=NONE\n'
} > "$tmp_uninstall"

{
    printf 'report_type=RESTORE_GUIDANCE\n'
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'backup=%s\n' "$PREUNINSTALL_BACKUP"
    printf 'verify_command=%s\n' "bash restore.sh --root '$ROOT_PREFIX' --verify-only '$PREUNINSTALL_BACKUP'"
    printf 'restore_command=%s\n' "bash restore.sh --root '$ROOT_PREFIX' '$PREUNINSTALL_BACKUP'"
    printf 'note=%s\n' 'Restore validates the complete manifest before changing files.'
} > "$tmp_restore"

for pair in "$tmp_uninstall:$uninstall_report" "$tmp_restore:$restore_report"; do
    tmp=${pair%%:*}
    final=${pair#*:}
    sync -f "$tmp" >/dev/null 2>&1 || sync
    mv -- "$tmp" "$final"
done
sync -f "$REPORT_DIR" >/dev/null 2>&1 || sync

log "uninstall report: $uninstall_report"
log "restore guidance: $restore_report"
log "system CUPS, SANE, Avahi, logs, reports, and backups were not removed"