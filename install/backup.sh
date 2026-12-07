#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

ROOT_PREFIX="${OCP_ROOT:-${ONECLOUD_ROOT:-/}}"
LABEL="manual"
VERIFY_DIR=""
PATHS=()

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

info() {
    printf '%s\n' "$*" >&2
}

usage() {
    cat <<'EOF'
Usage: backup.sh [--root PATH] [--label NAME] [--path RELATIVE_PATH ...]
       backup.sh [--root PATH] --verify BACKUP_DIR

Creates a timestamped backup under /var/lib/onecloud-printer/backup/.
Paths are relative to --root. Package metadata is captured from the target
dpkg database when available.
EOF
}

while (($#)); do
    case "$1" in
        --root)
            (($# >= 2)) || die "--root requires a value"
            ROOT_PREFIX=$2
            shift 2
            ;;
        --label)
            (($# >= 2)) || die "--label requires a value"
            LABEL=$2
            shift 2
            ;;
        --path)
            (($# >= 2)) || die "--path requires a value"
            PATHS+=("$2")
            shift 2
            ;;
        --verify)
            (($# >= 2)) || die "--verify requires a value"
            VERIFY_DIR=$2
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown argument: $1"
            ;;
    esac
done

ROOT_PREFIX="${ROOT_PREFIX%/}"
[[ -n "$ROOT_PREFIX" ]] || ROOT_PREFIX="/"

sha256_file() {
    sha256sum < "$1" | awk '{print $1}'
}

file_size() {
    wc -c < "$1" | tr -d '[:space:]'
}

fsync_file() {
    sync -f "$1" >/dev/null 2>&1 || sync
}

fsync_dir() {
    sync -f "$1" >/dev/null 2>&1 || sync
}

validate_relative_path() {
    local path=$1
    [[ -n "$path" ]] || return 1
    [[ "$path" != /* ]] || return 1
    [[ "$path" != *[$'\t\r\n']* ]] || return 1
    [[ "/$path/" != *"/../"* && "/$path/" != *"/./"* && "/$path/" != *"//"* ]] || return 1
}

verify_backup() {
    local backup_dir
    backup_dir=$(cd -- "$1" 2>/dev/null && pwd -P) || die "backup directory not found: $1"
    local manifest="$backup_dir/MANIFEST.sha256"
    local complete="$backup_dir/COMPLETE"
    local recorded_manifest_hash actual_manifest_hash
    local expected_hash expected_size relative source_file relative_dir
    local actual_hash actual_size count=0

    [[ -f "$manifest" && ! -L "$manifest" ]] || die "missing or unsafe manifest: $manifest"
    [[ -f "$complete" && ! -L "$complete" ]] || die "missing or unsafe completion marker: $complete"

    recorded_manifest_hash=$(awk -F= '$1 == "MANIFEST_SHA256" {print $2}' "$complete")
    actual_manifest_hash=$(sha256_file "$manifest")
    [[ -n "$recorded_manifest_hash" ]] || die "manifest hash missing from COMPLETE"
    [[ "$recorded_manifest_hash" == "$actual_manifest_hash" ]] || die "manifest checksum mismatch"

    while IFS=$'\t' read -r expected_hash expected_size relative || [[ -n "${expected_hash:-}" ]]; do
        [[ -n "$expected_hash" ]] || continue
        validate_relative_path "$relative" || die "unsafe manifest path: $relative"
        [[ "$expected_hash" =~ ^[0-9a-fA-F]{64}$ ]] || die "invalid SHA-256 for: $relative"
        [[ "$expected_size" =~ ^[0-9]+$ ]] || die "invalid size for: $relative"

        source_file="${backup_dir%/}/$relative"
        [[ -f "$source_file" && ! -L "$source_file" ]] || die "backup file missing or not regular: $relative"
        relative_dir=${source_file%/*}
        while [[ "${relative_dir:-/}" != "$backup_dir" ]]; do
            [[ -d "$relative_dir" && ! -L "$relative_dir" ]] || die "unsafe backup directory: $relative"
            relative_dir=${relative_dir%/*}
        done
        actual_size=$(file_size "$source_file")
        [[ "$actual_size" == "$expected_size" ]] || die "size mismatch: $relative"
        actual_hash=$(sha256_file "$source_file")
        [[ "$actual_hash" == "$expected_hash" ]] || die "checksum mismatch: $relative"
        count=$((count + 1))
    done < "$manifest"

    ((count > 0)) || die "manifest contains no files"
    printf 'VERIFIED %s (%s files)\n' "$backup_dir" "$count"
}

if [[ -n "$VERIFY_DIR" ]]; then
    verify_backup "$VERIFY_DIR"
    exit 0
fi

[[ "$LABEL" =~ ^[A-Za-z0-9._-]+$ ]] || die "label contains unsupported characters: $LABEL"

ROOT_REAL=$(cd -- "$ROOT_PREFIX" 2>/dev/null && pwd -P) || die "target root not found: $ROOT_PREFIX"
BACKUP_ROOT=${OCP_BACKUP_ROOT:-${ROOT_REAL%/}/var/lib/onecloud-printer/backup}
if [[ -z ${OCP_BACKUP_ROOT:-} ]]; then
    [[ ! -L "$BACKUP_ROOT" && $(readlink -m -- "$BACKUP_ROOT") == "$BACKUP_ROOT" ]] || die "unsafe backup directory: $BACKUP_ROOT"
fi
mkdir -p -- "$BACKUP_ROOT"
BACKUP_ROOT=$(cd -- "$BACKUP_ROOT" && pwd -P)

TMP_DIR=""
cleanup() {
    if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
        rm -rf -- "$TMP_DIR"
    fi
}
trap cleanup EXIT

TMP_DIR=$(mktemp -d "$BACKUP_ROOT/.tmp-${LABEL}.XXXXXX")
mkdir -p "$TMP_DIR/files"

for relative in "${PATHS[@]}"; do
    relative=${relative#./}
    relative=${relative%/}
    validate_relative_path "$relative" || die "unsafe source path: $relative"
    source_path="${ROOT_REAL%/}/$relative"
    [[ ! -L "$source_path" && $(readlink -m -- "$source_path") == "$source_path" ]] || die "unsafe backup source: $relative"
    if [[ ! -e "$source_path" ]]; then
        info "SKIP missing source: $relative"
        continue
    fi
    destination="$TMP_DIR/files/$relative"
    mkdir -p -- "${destination%/*}"
    cp -aT -- "$source_path" "$destination"
done

unsafe_member=$(find "$TMP_DIR/files" ! -type d ! -type f -print -quit)
[[ -z "$unsafe_member" ]] || die "backup contains non-regular member: ${unsafe_member#"$TMP_DIR"/}"

PACKAGE_MANAGER="NOT_AVAILABLE"
DPKG_DIR="${ROOT_REAL%/}/var/lib/dpkg"
if [[ -r "$DPKG_DIR/status" ]] && command -v dpkg-query >/dev/null 2>&1; then
    PACKAGE_MANAGER="dpkg"
fi

{
    printf 'captured_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'package_manager=%s\n' "$PACKAGE_MANAGER"
    if [[ "$PACKAGE_MANAGER" == "dpkg" ]]; then
        dpkg-query --admindir="$DPKG_DIR" -W -f='${binary:Package}\t${Version}\t${Status}\n' || {
            printf 'dpkg-query failed\n'
            exit 1
        }
    else
        printf 'package_state=NOT_AVAILABLE (target dpkg database or dpkg-query unavailable)\n'
    fi
} > "$TMP_DIR/package-state.txt"

BACKUP_ID="$(date -u +%Y%m%dT%H%M%SZ)-${LABEL}-$$"
{
    printf 'backup_id=%s\n' "$BACKUP_ID"
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'root_prefix=%s\n' "$ROOT_PREFIX"
    printf 'label=%s\n' "$LABEL"
    printf 'package_manager=%s\n' "$PACKAGE_MANAGER"
} > "$TMP_DIR/metadata.txt"

: > "$TMP_DIR/MANIFEST.sha256"
# Include package and metadata files in the manifest. Rebuild once so every
# persisted file except COMPLETE itself is covered.
while IFS= read -r -d '' file; do
    relative=${file#"$TMP_DIR"/}
    case "$relative" in
        MANIFEST.sha256|COMPLETE) continue ;;
    esac
    validate_relative_path "$relative" || die "unsupported backup filename: $relative"
    printf '%s\t%s\t%s\n' \
        "$(sha256_file "$file")" \
        "$(file_size "$file")" \
        "$relative" >> "$TMP_DIR/MANIFEST.sha256"
done < <(find "$TMP_DIR" -type f -print0 | LC_ALL=C sort -z)

fsync_file "$TMP_DIR/MANIFEST.sha256"
{
    printf 'backup_id=%s\n' "$BACKUP_ID"
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'MANIFEST_SHA256=%s\n' "$(sha256_file "$TMP_DIR/MANIFEST.sha256")"
} > "$TMP_DIR/COMPLETE"
fsync_file "$TMP_DIR/COMPLETE"
fsync_dir "$TMP_DIR"

verify_backup "$TMP_DIR" >/dev/null
FINAL_DIR="$BACKUP_ROOT/$BACKUP_ID"
[[ ! -e "$FINAL_DIR" ]] || die "backup target already exists: $FINAL_DIR"
mv -T -- "$TMP_DIR" "$FINAL_DIR"
TMP_DIR=""
fsync_dir "$BACKUP_ROOT"

printf '%s\n' "$FINAL_DIR"
