#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_PREFIX="${OCP_ROOT:-/}"
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd)
SERVICE_DIR="$SCRIPT_DIR"
if [[ ! -f "$SERVICE_DIR/onecloud-printer.service" ]]; then
    SERVICE_DIR="$PROJECT_ROOT/install"
fi
TMP_ROOT=""

cleanup() {
    if [[ -n "$TMP_ROOT" && -d "$TMP_ROOT" ]]; then
        rm -rf -- "$TMP_ROOT"
    fi
}
trap cleanup EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; return 1; }
pass() { printf 'PASS: %s\n' "$*"; }

assert_file() { [[ -f "$1" ]] || fail "missing file: $1"; }
assert_contains() { grep -Fq -- "$2" "$1" || fail "missing '$2' in $1"; }
assert_not_contains() { ! grep -Fq -- "$2" "$1" || fail "unexpected '$2' in $1"; }

required=(
    install/onecloud-printer.service
    install/onecloud-scan.service
    install/onecloud-diagnose.service
    install/99-onecloud-printer.rules
    install/install.sh
    install/uninstall.sh
    install/backup.sh
    install/restore.sh
    install/logrotate.conf
    src/service-printer.sh
    src/service-scan.sh
    test/test_install.sh
)
for relative in "${required[@]}"; do
    assert_file "$PROJECT_ROOT/$relative"
done
pass "required files exist"

for script in install/install.sh install/uninstall.sh install/backup.sh install/restore.sh src/service-printer.sh src/service-scan.sh test/test_install.sh; do
    bash -n "$PROJECT_ROOT/$script" || fail "bash syntax: $script"
done
pass "bash syntax"

# Static service independence and bounded restart checks.
for service in printer scan diagnose; do
    file="$SERVICE_DIR/onecloud-$service.service"
    assert_not_contains "$file" 'Requires='
    assert_not_contains "$file" 'Wants='
    assert_contains "$file" 'StartLimitBurst='
    assert_contains "$file" 'StartLimitIntervalSec='
    assert_contains "$file" 'Restart=on-failure'
done
assert_contains "$SERVICE_DIR/onecloud-diagnose.service" 'Type=oneshot'
assert_not_contains "$SERVICE_DIR/onecloud-diagnose.service" 'After=onecloud-printer'
assert_contains "$SERVICE_DIR/onecloud-diagnose.service" 'ExecStart=/bin/bash /usr/local/lib/onecloud-printer/service-diagnose.sh'
assert_not_contains "$SERVICE_DIR/onecloud-diagnose.service" 'After=onecloud-scan'
pass "services independent and restart-bounded"

assert_contains "$SERVICE_DIR/99-onecloud-printer.rules" 'idVendor}=="04e8"'
assert_contains "$SERVICE_DIR/99-onecloud-printer.rules" 'idProduct}=="3419"'
assert_contains "$SERVICE_DIR/99-onecloud-printer.rules" 'onecloud-printer.service'
assert_contains "$SERVICE_DIR/99-onecloud-printer.rules" 'onecloud-scan.service'
assert_contains "$SERVICE_DIR/logrotate.conf" '/var/log/onecloud-printer/*.log'
pass "udev and logrotate rules"

for script in install/install.sh install/uninstall.sh install/backup.sh install/restore.sh; do
    assert_not_contains "$PROJECT_ROOT/$script" 'apt-get install'
    assert_not_contains "$PROJECT_ROOT/$script" 'apt install'
    assert_not_contains "$PROJECT_ROOT/$script" 'dpkg -i'
    assert_not_contains "$PROJECT_ROOT/$script" 'yum install'
done
pass "no package installation commands"

for script in src/service-printer.sh src/service-scan.sh; do
    assert_contains "$PROJECT_ROOT/$script" 'AUTO_PRINT_TEST'
    assert_contains "$PROJECT_ROOT/$script" 'USB_WAIT_TIMEOUT=180'
done
assert_contains "$PROJECT_ROOT/src/service-printer.sh" 'no print test performed'
assert_contains "$PROJECT_ROOT/src/service-scan.sh" 'AUTO_SCAN_TEST'
assert_contains "$PROJECT_ROOT/src/service-scan.sh" 'AUTO_ADF_TEST'
assert_contains "$PROJECT_ROOT/src/service-scan.sh" 'no scan or ADF feed is permitted'
pass "service scripts honor safe defaults"

# Manifest creation, verification, and tamper detection.
TMP_ROOT=$(mktemp -d)
mkdir -p "$TMP_ROOT/etc/onecloud-printer"
printf 'original config\n' > "$TMP_ROOT/etc/onecloud-printer/config"
BACKUP_ROOT="$TMP_ROOT/backup-store"
backup_dir=$(OCP_BACKUP_ROOT="$BACKUP_ROOT" bash "$SERVICE_DIR/backup.sh" --root "$TMP_ROOT" --label test --path etc/onecloud-printer)
[[ -d "$backup_dir" ]] || fail "backup directory not created"
[[ -f "$backup_dir/MANIFEST.sha256" ]] || fail "manifest not created"
[[ -f "$backup_dir/COMPLETE" ]] || fail "completion marker not created"
awk -F '\t' '$1 ~ /^[0-9a-f]{64}$/ && $2 ~ /^[0-9]+$/ && $3 == "files/etc/onecloud-printer/config" { found=1 } END { exit !found }' "$backup_dir/MANIFEST.sha256" || fail "relative path missing from manifest"
bash "$SERVICE_DIR/backup.sh" --verify "$backup_dir" >/dev/null || fail "fresh backup failed verification"
pass "backup manifest and verification"

backup_file="$backup_dir/files/etc/onecloud-printer/config"
printf 'tampered\n' > "$backup_file"
if bash "$SERVICE_DIR/backup.sh" --verify "$backup_dir" >/dev/null 2>&1; then
    fail "tamper was not detected"
fi
pass "tamper detection"

# Restore must refuse checksum failure, preserve the backup and emit an error report.
if bash "$SERVICE_DIR/restore.sh" --root "$TMP_ROOT" "$backup_dir" >/dev/null 2>&1; then
    fail "restore accepted tampered backup"
fi
grep -Fq 'tampered' "$backup_file" || fail "failed restore altered source backup"
grep -Fq 'status=FAIL' "$TMP_ROOT/var/lib/onecloud-printer/reports/"restore-error-*.txt || fail "restore error report missing"
pass "restore refuses tampered backup and reports error"

# Fresh backup can restore, and a pre-restore backup is produced.
printf 'changed config\n' > "$TMP_ROOT/etc/onecloud-printer/config"
fresh_backup=$(OCP_BACKUP_ROOT="$BACKUP_ROOT" bash "$SERVICE_DIR/backup.sh" --root "$TMP_ROOT" --label restore-test --path etc/onecloud-printer)
printf 'later user edit\n' > "$TMP_ROOT/etc/onecloud-printer/config"
OCP_BACKUP_ROOT="$BACKUP_ROOT" bash "$SERVICE_DIR/restore.sh" --root "$TMP_ROOT" "$fresh_backup" >/dev/null || fail "valid restore failed"
grep -Fq 'changed config' "$TMP_ROOT/etc/onecloud-printer/config" || fail "restore content mismatch"
pass "verified restore"

# Install/uninstall scope in a fake root.
LIVE_ROOT="$TMP_ROOT/live"
mkdir -p "$LIVE_ROOT/usr/bin" "$LIVE_ROOT/etc/systemd/system" "$LIVE_ROOT/var/lib/onecloud-printer"
preserved_unit="$LIVE_ROOT/etc/systemd/system/cups.service"
printf 'system cups unit\n' > "$preserved_unit"
OCP_ROOT="$LIVE_ROOT" OCP_BACKUP_ROOT="$LIVE_ROOT/var/lib/onecloud-printer/backup" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/install.sh" >/dev/null
[[ -f "$LIVE_ROOT/etc/systemd/system/onecloud-printer.service" ]] || fail "printer unit not installed"
[[ -f "$LIVE_ROOT/etc/onecloud-printer/config" ]] || fail "config not installed"
[[ -f "$LIVE_ROOT/var/lib/onecloud-printer/install-state.txt" ]] || fail "install state missing"
grep -Fq 'AUTO_PRINT_TEST=0' "$LIVE_ROOT/etc/onecloud-printer/config" || fail "safe print default missing"
grep -Fq 'USB_WAIT_TIMEOUT=180' "$LIVE_ROOT/etc/onecloud-printer/config" || fail "USB timeout missing"
pass "install in fake root"

OCP_ROOT="$LIVE_ROOT" OCP_BACKUP_ROOT="$LIVE_ROOT/var/lib/onecloud-printer/backup" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/uninstall.sh" >/dev/null
[[ ! -e "$LIVE_ROOT/etc/systemd/system/onecloud-printer.service" ]] || fail "project unit remained"
[[ -f "$preserved_unit" ]] || fail "uninstall removed pre-existing system unit"
[[ -f "$LIVE_ROOT/etc/onecloud-printer/config" ]] || fail "uninstall removed preserved config"
[[ -d "$LIVE_ROOT/var/lib/onecloud-printer/backup" ]] || fail "uninstall removed backup"
grep -Fq 'system_packages_removed=NONE' "$LIVE_ROOT/var/lib/onecloud-printer/reports/"uninstall-*.txt || fail "uninstall report incorrect"
pass "uninstall scope and report"

printf 'all install/lifecycle tests passed\n'
