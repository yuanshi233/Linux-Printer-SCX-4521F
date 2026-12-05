#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

ROOT_PREFIX="${OCP_ROOT:-/}"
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
Paths are relative to --root. The dpkg package state is captured when
dpkg-query is available; RPM is intentionally not required.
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

root_path() {
    local relative=${1#/}
    if [[ "$ROOT_PREFIX" == "/" ]]; then
        printf '/%s\n' "$relative"
    else
        printf '%s/%s\n' "$ROOT_PREFIX" "$relative"
    fi
}

sha256_file() {
    sha256sum "$1" | awk '{print $1}'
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
    [[ "$path" != *$'\n'* ]] || return 1
    [[ "/$path/" != *"/../"* ]] || return 1
}

verify_backup() {
    local backup_dir=$1
    local manifest="$backup_dir/MANIFEST.sha256"
    local complete="$backup_dir/COMPLETE"
    local recorded_manifest_hash actual_manifest_hash
    local expected_hash expected_size relative source_file
    local actual_hash actual_size count=0

    [[ -d "$backup_dir" ]] || die "backup directory not found: $backup_dir"
    [[ -f "$manifest" ]] || die "manifest not found: $manifest"
    [[ -f "$complete" ]] || die "completion marker not found: $complete"

    recorded_manifest_hash=$(awk -F= '$1 == "MANIFEST_SHA256" {print $2}' "$complete")
    actual_manifest_hash=$(sha256_file "$manifest")
    [[ -n "$recorded_manifest_hash" ]] || die "manifest hash missing from COMPLETE"
    [[ "$recorded_manifest_hash" == "$actual_manifest_hash" ]] || die "manifest checksum mismatch"

    while IFS=$'\t' read -r expected_hash expected_size relative || [[ -n "${expected_hash:-}" ]]; do
        [[ -n "$expected_hash" ]] || continue
        validate_relative_path "$relative" || die "unsafe manifest path: $relative"
        [[ "$expected_hash" =~ ^[0-9a-fA-F]{64}$ ]] || die "invalid SHA-256 for: $relative"
        [[ "$expected_size" =~ ^[0-9]+$ ]] || die "invalid size for: $relative"

        source_file="$backup_dir/$relative"
        [[ -f "$source_file" && ! -L "$source_file" ]] || die "backup file missing or not regular: $relative"
    relative_dir=$(dirname -- "$source_file")
    while [[ "$relative_dir" != "$backup_dir" ]]; do
        [[ -d "$relative_dir" && ! -L "$relative_dir" ]] || die "unsafe backup directory: $relative"
        relative_dir=$(dirname -- "$relative_dir")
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

BACKUP_ROOT="${OCP_BACKUP_ROOT:-$(root_path var/lib/onecloud-printer/backup)}"
mkdir -p "$BACKUP_ROOT"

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
    validate_relative_path "$relative" || die "unsafe source path: $relative"
    source_path=$(root_path "$relative")
    if [[ ! -e "$source_path" ]]; then
        info "SKIP missing source: $relative"
        continue
    fi
    [[ ! -L "$source_path" ]] || die "backup refuses symlink: $relative"
    destination="$TMP_DIR/files/$relative"
    mkdir -p "$(dirname -- "$destination")"
    cp -a -- "$source_path" "$destination"
done

symlink=$(find "$TMP_DIR/files" -type l -print -quit)
[[ -z "$symlink" ]] || die "backup contains symlink: ${symlink#"$TMP_DIR"/}"

PACKAGE_MANAGER="NOT_AVAILABLE"
if command -v dpkg-query >/dev/null 2>&1; then
    PACKAGE_MANAGER="dpkg"
fi

{
    printf 'captured_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'package_manager=%s\n' "$PACKAGE_MANAGER"
    if [[ "$PACKAGE_MANAGER" == "dpkg" ]]; then
        dpkg-query -W -f='${binary:Package}\t${Version}\t${Status}\n' || {
            printf 'dpkg-query failed\n'
            exit 1
        }
    else
        printf 'package_state=NOT_AVAILABLE (dpkg-query not found)\n'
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
while IFS= read -r file; do
    relative=${file#"$TMP_DIR"/}
    case "$relative" in
        MANIFEST.sha256|COMPLETE) continue ;;
    esac
    printf '%s\t%s\t%s\n' \
        "$(sha256_file "$file")" \
        "$(file_size "$file")" \
        "$relative" >> "$TMP_DIR/MANIFEST.sha256"
done < <(find "$TMP_DIR" -type f -print | LC_ALL=C sort)

fsync_file "$TMP_DIR/MANIFEST.sha256"
{
    printf 'backup_id=%s\n' "$BACKUP_ID"
    printf 'created_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'MANIFEST_SHA256=%s\n' "$(sha256_file "$TMP_DIR/MANIFEST.sha256")"
} > "$TMP_DIR/COMPLETE"
fsync_file "$TMP_DIR/COMPLETE"
fsync_dir "$TMP_DIR"

FINAL_DIR="$BACKUP_ROOT/$BACKUP_ID"
[[ ! -e "$FINAL_DIR" ]] || die "backup target already exists: $FINAL_DIR"
mv -- "$TMP_DIR" "$FINAL_DIR"
TMP_DIR=""
fsync_dir "$BACKUP_ROOT"

verify_backup "$FINAL_DIR" >/dev/null
printf '%s\n' "$FINAL_DIR"
