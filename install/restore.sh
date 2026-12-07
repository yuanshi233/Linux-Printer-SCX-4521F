#!/usr/bin/env bash
set -Eeuo pipefail
umask 027

ROOT_PREFIX="${OCP_ROOT:-${ONECLOUD_ROOT:-/}}"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
BACKUP_DIR=""
VERIFY_ONLY=0

usage() {
    cat <<'EOF'
Usage: restore.sh [--root PATH] --verify-only BACKUP_DIR
       restore.sh [--root PATH] BACKUP_DIR

Verifies the backup and checks all file targets before restoring. Creates a
pre-restore backup of existing target files. Restore replaces files individually
and leaves other paths, packages and service state in place.
EOF
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '%s\n' "$*" >&2; }

while (($#)); do
    case "$1" in
        --root)
            (($# >= 2)) || die "--root requires a value"
            ROOT_PREFIX=$2
            shift 2
            ;;
        --verify-only)
            (($# >= 2)) || die "--verify-only requires a value"
            VERIFY_ONLY=1
            BACKUP_DIR=$2
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --*)
            die "unknown option: $1"
            ;;
        *)
            [[ -z "$BACKUP_DIR" ]] || die "multiple backup directories supplied"
            BACKUP_DIR=$1
            shift
            ;;
    esac
done

[[ -n "$BACKUP_DIR" ]] || { usage >&2; exit 2; }
ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"
BACKUP_SCRIPT="$SCRIPT_DIR/backup.sh"
[[ -f "$BACKUP_SCRIPT" ]] || die "backup.sh not found next to restore.sh"
[[ ! -L "${BACKUP_DIR%/}" ]] || die "backup directory must not be a symlink"
BACKUP_DIR=$(cd -- "$BACKUP_DIR" 2>/dev/null && pwd -P) || die "backup directory not found: $BACKUP_DIR"
ROOT_REAL=$(cd -- "$ROOT_PREFIX" 2>/dev/null && pwd -P) || die "target root not found: $ROOT_PREFIX"
REPORT_DIR="${ROOT_REAL%/}/var/lib/onecloud-printer/reports"
[[ ! -L "$REPORT_DIR" && $(readlink -m -- "$REPORT_DIR") == "$REPORT_DIR" ]] || die "unsafe report directory: $REPORT_DIR"

write_error_report() {
    local reason=$1
    local stamp report tmp
    mkdir -p -- "$REPORT_DIR"
    stamp=$(date -u +%Y%m%dT%H%M%SZ)
    report="$REPORT_DIR/restore-error-$stamp-$$.txt"
    tmp="$report.tmp.$$"
    {
        printf 'report_type=RESTORE_ERROR\n'
        printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        printf 'backup=%s\n' "$BACKUP_DIR"
        printf 'target_root=%s\n' "$ROOT_PREFIX"
        printf 'status=FAIL\n'
        printf 'reason=%s\n' "$reason"
        printf 'automatic_restore=REFUSED\n'
        printf 'original_backup_preserved=YES\n'
    } > "$tmp"
    sync -f "$tmp" >/dev/null 2>&1 || sync
    mv -- "$tmp" "$report"
    sync -f "$REPORT_DIR" >/dev/null 2>&1 || sync
    log "restore error report: $report"
}

if ! verify_output=$(bash "$BACKUP_SCRIPT" --verify "$BACKUP_DIR" 2>&1); then
    write_error_report "$verify_output"
    die "manifest verification failed; automatic restore refused"
fi

if ((VERIFY_ONLY)); then
    printf '%s\n' "$verify_output"
    exit 0
fi

mapfile -t restore_paths < <(
    awk -F '\t' '$3 ~ /^files\// {print substr($3, 7)}' "$BACKUP_DIR/MANIFEST.sha256"
)
((${#restore_paths[@]} > 0)) || {
    write_error_report "manifest contains no restore paths"
    die "manifest contains no restore paths"
}

refuse_target() {
    write_error_report "$1"
    die "$1"
}

# Check every target before backing up or replacing any file.
backup_args=(--root "$ROOT_REAL" --label pre-restore)
for relative in "${restore_paths[@]}"; do
    target="${ROOT_REAL%/}/$relative"
    if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
        refuse_target "target is not a regular file: $relative"
    fi
    parent=${target%/*}
    while [[ "${parent:-/}" != "$ROOT_REAL" ]]; do
        if [[ -L "$parent" || ( -e "$parent" && ! -d "$parent" ) ]]; then
            refuse_target "unsafe target parent: $relative"
        fi
        parent=${parent%/*}
    done
    backup_args+=(--path "$relative")
done
mkdir -p -- "$REPORT_DIR"
prerestore_backup=$(bash "$BACKUP_SCRIPT" "${backup_args[@]}")
log "pre-restore backup: $prerestore_backup"

restored=0
for relative in "${restore_paths[@]}"; do
    target="${ROOT_REAL%/}/$relative"
    target_parent=${target%/*}
    target_parent=${target_parent:-/}
    [[ $(readlink -m -- "$target_parent") == "$target_parent" ]] || die "unsafe target parent: $relative"
    mkdir -p -- "$target_parent"
    [[ ! -L "$target" ]] || die "target is symlink: $relative"
    tmp=$(mktemp "${target_parent%/}/.restore.XXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    cp -p -- "$BACKUP_DIR/files/$relative" "$tmp"
    sync -f "$tmp" >/dev/null 2>&1 || sync
    mv -T -- "$tmp" "$target"
    trap - EXIT
    restored=$((restored + 1))
done

stamp=$(date -u +%Y%m%dT%H%M%SZ)
report="$REPORT_DIR/restore-$stamp-$$.txt"
tmp="$report.tmp.$$"
{
    printf 'report_type=RESTORE\n'
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'status=PASS\n'
    printf 'backup=%s\n' "$BACKUP_DIR"
    printf 'prerestore_backup=%s\n' "$prerestore_backup"
    printf 'restored_files=%s\n' "$restored"
    printf 'target_root=%s\n' "$ROOT_PREFIX"
} > "$tmp"
sync -f "$tmp" >/dev/null 2>&1 || sync
mv -- "$tmp" "$report"
sync -f "$REPORT_DIR" >/dev/null 2>&1 || sync

log "restore report: $report"
printf '%s\n' "$report"