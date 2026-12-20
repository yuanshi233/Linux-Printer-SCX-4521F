#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=../src/lib/common.sh
. "$SCRIPT_DIR/../src/lib/common.sh"
# Do not let command substitution turn a root ending in a newline into another path.
ROOT_PREFIX=$(onecloud_root && printf '.')
ROOT_PREFIX=${ROOT_PREFIX%$'\n.'}
SKIP_SYSTEMD=${OCP_SKIP_SYSTEMD:-0}

ROOT_BASE=$ROOT_PREFIX
[[ "$ROOT_PREFIX" != / ]] || ROOT_BASE=""

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

BACKUP_SCRIPT="$SCRIPT_DIR/backup.sh"
[[ -f "$BACKUP_SCRIPT" ]] || die "backup.sh not found next to uninstall.sh"
RESTORE_SCRIPT="$SCRIPT_DIR/restore.sh"
[[ -f "$RESTORE_SCRIPT" ]] || die "restore.sh not found next to uninstall.sh"

ROOT_REAL=$(cd -- "$ROOT_PREFIX" 2>/dev/null && pwd -P) || die "target root not found: $ROOT_PREFIX"
# shellcheck source=project-files.sh
. "$SCRIPT_DIR/project-files.sh"
paths=()
backup_paths=(--path etc/onecloud-printer/onecloud-printer.conf)
for entry in "${PROJECT_FILES[@]}"; do
    read -r _ _ target <<< "$entry"
    path="$ROOT_BASE/$target"
    [[ ! -e $path || -f $path ]] && [[ ! -L $path ]] || die "managed path is not a regular file: $path"
    paths+=("$target")
    backup_paths+=(--path "$target")
done

REPORT_DIR="${ROOT_REAL%/}/var/lib/onecloud-printer/reports"
[[ ! -L "$REPORT_DIR" && $(readlink -m -- "$REPORT_DIR") == "$REPORT_DIR" ]] || die "unsafe report directory: $REPORT_DIR"
mkdir -p -- "$REPORT_DIR"

PREUNINSTALL_BACKUP=$(
    bash "$BACKUP_SCRIPT" --root "$ROOT_PREFIX" --label pre-uninstall "${backup_paths[@]}"
)
log "pre-uninstall backup: $PREUNINSTALL_BACKUP"

if [[ "$ROOT_PREFIX" != "/" || "$SKIP_SYSTEMD" == "1" ]]; then
    log "systemctl/udevadm skipped for non-live or OCP_SKIP_SYSTEMD=1 test environment"
else
    command -v systemctl >/dev/null 2>&1 || die "systemctl is required on the live target"
    installed_units=()
    for unit in "${PROJECT_UNITS[@]}"; do
        [[ ! -f "/etc/systemd/system/$unit" ]] || installed_units+=("$unit")
    done
    if ((${#installed_units[@]})); then
        systemctl disable --now "${installed_units[@]}" || die "could not stop and disable project units; files retained"
    fi
fi

removed=()
for relative in "${paths[@]}"; do
    path="$ROOT_BASE/$relative"
    if [[ -e "$path" || -L "$path" ]]; then
        rm -f -- "$path"
        removed+=("$relative")
    fi
done

LIB_DIR="$ROOT_BASE/usr/local/lib/onecloud-printer"
# Empty project directories can be removed. Local additions stay in place.
for dir in "$LIB_DIR/lib" "$LIB_DIR/print" "$LIB_DIR/scan" "$LIB_DIR/network" "$LIB_DIR"; do
    [[ ! -d $dir || -L $dir ]] || rmdir -- "$dir" 2>/dev/null || true
done

if [[ "$ROOT_PREFIX" == "/" && "$SKIP_SYSTEMD" != "1" ]]; then
    systemctl daemon-reload
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules
    fi
fi

stamp=$(date -u +%Y%m%dT%H%M%SZ)
uninstall_report="$REPORT_DIR/uninstall-$stamp-$$.txt"
restore_report="$REPORT_DIR/restore-guidance-$stamp-$$.txt"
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
    printf 'verify_command=bash %q --root %q --verify-only %q\n' "$RESTORE_SCRIPT" "$ROOT_REAL" "$PREUNINSTALL_BACKUP"
    printf 'restore_command=bash %q --root %q %q\n' "$RESTORE_SCRIPT" "$ROOT_REAL" "$PREUNINSTALL_BACKUP"
    printf 'note=%s\n' 'Restore replaces backed-up files individually. Manage systemd enablement and package state separately.'
} > "$tmp_restore"

sync -f "$tmp_uninstall" "$tmp_restore" >/dev/null 2>&1 || sync
mv -T -- "$tmp_uninstall" "$uninstall_report"
mv -T -- "$tmp_restore" "$restore_report"
sync -f "$REPORT_DIR" >/dev/null 2>&1 || sync

log "uninstall report: $uninstall_report"
log "restore guidance: $restore_report"
log "system CUPS, SANE, Avahi, logs, reports, and backups were not removed"