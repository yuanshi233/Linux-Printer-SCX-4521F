#!/usr/bin/env bash
set -Eeuo pipefail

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
    install/project-files.sh
    install/uninstall.sh
    install/backup.sh
    install/restore.sh
    install/logrotate.conf
    src/service-printer.sh
    src/service-scan.sh
    src/diagnose.sh
    src/lib/common.sh
    test/test_install.sh
)
for relative in "${required[@]}"; do
    assert_file "$PROJECT_ROOT/$relative"
done
pass "required files exist"

for script in install/install.sh install/uninstall.sh install/backup.sh install/restore.sh src/service-printer.sh src/service-scan.sh src/diagnose.sh install/install.sh test/test_install.sh; do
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
    assert_contains "$file" 'Restart=no'
    assert_not_contains "$file" 'RemainAfterExit=yes'
done
assert_contains "$SERVICE_DIR/onecloud-diagnose.service" 'Type=oneshot'
assert_contains "$SERVICE_DIR/onecloud-diagnose.service" 'StateDirectory=onecloud-printer'
assert_not_contains "$SERVICE_DIR/onecloud-diagnose.service" 'After=onecloud-printer'
assert_contains "$SERVICE_DIR/onecloud-diagnose.service" 'ExecStart=/bin/bash /usr/local/lib/onecloud-printer/service-diagnose.sh'
assert_not_contains "$SERVICE_DIR/onecloud-diagnose.service" 'After=onecloud-scan'
pass "services independent and restart-bounded"

# Git-tracked config/unit files must not be executable; run from repo when available.
if git -C "$PROJECT_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    for relative in install/onecloud-printer.service install/onecloud-scan.service install/onecloud-diagnose.service install/99-onecloud-printer.rules config/onecloud-printer.conf; do
        mode=$(git -C "$PROJECT_ROOT" ls-files -s -- "$relative" | awk '{print $1}')
        [[ $mode == 100644 ]] || fail "unexpected Git mode for $relative: $mode"
    done
fi
pass "tracked config/unit files are non-executable"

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

assert_contains "$PROJECT_ROOT/src/lib/common.sh" 'AUTO_PRINT_TEST'
assert_contains "$PROJECT_ROOT/config/onecloud-printer.conf" 'USB_WAIT_TIMEOUT=180'
assert_contains "$PROJECT_ROOT/src/service-printer.sh" 'no print test performed'
assert_contains "$PROJECT_ROOT/src/lib/common.sh" 'AUTO_SCAN_TEST'
assert_contains "$PROJECT_ROOT/src/lib/common.sh" 'AUTO_ADF_TEST'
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
awk -F '\t' 'length($1) == 64 && $1 ~ /^[0-9a-f]+$/ && $2 ~ /^[0-9]+$/ && $3 == "files/etc/onecloud-printer/config" { found=1 } END { exit !found }' "$backup_dir/MANIFEST.sha256" || fail "relative path missing from manifest"
bash "$SERVICE_DIR/backup.sh" --verify "$backup_dir" >/dev/null || fail "fresh backup failed verification"
pass "backup manifest and verification"

# A failed package query can leave partial stdout, but must not publish it.
mkdir -p "$TMP_ROOT/bin" "$TMP_ROOT/var/lib/dpkg"
: > "$TMP_ROOT/var/lib/dpkg/status"
cat > "$TMP_ROOT/bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
printf 'partial package output\n'
exit 2
EOF
chmod +x "$TMP_ROOT/bin/dpkg-query"
backup_status=0
PATH="$TMP_ROOT/bin:$PATH" OCP_BACKUP_ROOT="$BACKUP_ROOT" \
    bash "$SERVICE_DIR/backup.sh" --root "$TMP_ROOT" --label dpkg-failure --path etc/onecloud-printer \
    > "$TMP_ROOT/backup.out" 2> "$TMP_ROOT/backup.err" || backup_status=$?
[[ "$backup_status" == 1 ]] || fail "expected backup exit 1 after dpkg-query failure, got $backup_status"
assert_contains "$TMP_ROOT/backup.err" 'dpkg-query failed'
[[ ! -s "$TMP_ROOT/backup.out" ]] || fail 'failed backup emitted a result to stdout'
[[ $(find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -print) == "$backup_dir" ]] || fail 'failed backup left an incomplete or published directory'
bash "$SERVICE_DIR/backup.sh" --verify "$backup_dir" >/dev/null || fail 'failed package query affected the complete backup'
rm -- "$TMP_ROOT/var/lib/dpkg/status"
pass 'dpkg-query failure is reported without publishing a partial backup'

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

timeout 5 bash "$SERVICE_DIR/backup.sh" --verify "$fresh_backup/" >/dev/null || fail 'backup verification rejected a trailing slash'
mkdir -p "$TMP_ROOT/restore-conflict/etc/onecloud-printer/config"
printf 'source before backup\n' > "$TMP_ROOT/etc/onecloud-printer/another-config"
conflict_backup=$(OCP_BACKUP_ROOT="$BACKUP_ROOT" bash "$SERVICE_DIR/backup.sh" --root "$TMP_ROOT" --path etc/onecloud-printer)
printf 'keep original target\n' > "$TMP_ROOT/restore-conflict/etc/onecloud-printer/another-config"
if OCP_BACKUP_ROOT="$BACKUP_ROOT" bash "$SERVICE_DIR/restore.sh" --root "$TMP_ROOT/restore-conflict" "$conflict_backup" >/dev/null 2>&1; then
    fail 'restore accepted a directory where a regular file was expected'
fi
assert_contains "$TMP_ROOT/restore-conflict/etc/onecloud-printer/another-config" 'keep original target'
[[ -z $(find "$TMP_ROOT/restore-conflict/etc/onecloud-printer/config" -mindepth 1 -print -quit) ]] || fail 'restore moved a file inside the conflicting directory'
pass 'restore preflights all file targets before replacing any file'

# Manifest validation failure must never restore even one target byte.
TMP_RESTORE="$TMP_ROOT/restore-failure"
mkdir -p "$TMP_RESTORE/root/etc/onecloud-printer"
printf 'original\n' > "$TMP_RESTORE/root/etc/onecloud-printer/onecloud-printer.conf"
restore_backup=$(OCP_BACKUP_ROOT="$TMP_RESTORE/backups" bash "$SERVICE_DIR/backup.sh" --root "$TMP_RESTORE/root" --label restore-failure --path etc/onecloud-printer)
printf 'user-change\n' > "$TMP_RESTORE/root/etc/onecloud-printer/onecloud-printer.conf"
printf 'tampered\n' > "$restore_backup/files/etc/onecloud-printer/onecloud-printer.conf"
if bash "$SERVICE_DIR/restore.sh" --root "$TMP_RESTORE/root" "$restore_backup" >/dev/null 2>&1; then
    fail "tampered restore unexpectedly succeeded"
fi
grep -Fq 'user-change' "$TMP_RESTORE/root/etc/onecloud-printer/onecloud-printer.conf" || fail "tampered restore modified target"
grep -Fq 'automatic_restore=REFUSED' "$TMP_RESTORE/root/var/lib/onecloud-printer/reports/"restore-error-*.txt || fail "restore refusal report missing"
pass "checksum failure never restores"

# A pre-existing symlink in the target path must not let restore escape root.
TMP_LINK="$TMP_ROOT/restore-symlink"
mkdir -p "$TMP_LINK/root/etc/onecloud-printer" "$TMP_LINK/outside"
printf 'inside\n' > "$TMP_LINK/root/etc/onecloud-printer/onecloud-printer.conf"
link_backup=$(OCP_BACKUP_ROOT="$TMP_LINK/backups" bash "$SERVICE_DIR/backup.sh" --root "$TMP_LINK/root" --label restore-symlink --path etc/onecloud-printer)
rm -rf "$TMP_LINK/root/etc/onecloud-printer"
ln -s "$TMP_LINK/outside" "$TMP_LINK/root/etc/onecloud-printer"
if bash "$SERVICE_DIR/restore.sh" --root "$TMP_LINK/root" "$link_backup" >/dev/null 2>&1; then
    fail "symlink-escaping restore succeeded"
fi
[[ -z "$(find "$TMP_LINK/outside" -mindepth 1 -print -quit)" ]] || fail "restore escaped into symlink target"
printf 'outside\n' > "$TMP_LINK/outside/onecloud-printer.conf"
if OCP_BACKUP_ROOT="$TMP_LINK/backups" bash "$SERVICE_DIR/backup.sh" --root "$TMP_LINK/root" --path etc/onecloud-printer/onecloud-printer.conf >/dev/null 2>&1; then
    fail 'backup followed a source parent symlink'
fi
pass "backup and restore refuse symlink escape"

# Install/uninstall scope in a fake root.
LIVE_ROOT="$TMP_ROOT/live root's"
mkdir -p "$LIVE_ROOT/usr/bin" "$LIVE_ROOT/etc/systemd/system" "$LIVE_ROOT/var/lib/onecloud-printer"
preserved_unit="$LIVE_ROOT/etc/systemd/system/cups.service"
printf 'system cups unit\n' > "$preserved_unit"
network_scan_units=(airsane.service saned.socket)
for unit in "${network_scan_units[@]}"; do
    printf 'existing %s\n' "$unit" > "$LIVE_ROOT/etc/systemd/system/$unit"
done
preserved_configs=(cups/cupsd.conf sane.d/dll.conf sane.d/saned.conf avahi/avahi-daemon.conf avahi/services/site-scan.service)
for service_config in "${preserved_configs[@]}"; do
    mkdir -p -- "$LIVE_ROOT/etc/${service_config%/*}"
    printf 'existing %s\n' "$service_config" > "$LIVE_ROOT/etc/$service_config"
done
OCP_ROOT="$LIVE_ROOT" OCP_BACKUP_ROOT="$LIVE_ROOT/var/lib/onecloud-printer/backup" OCP_CONFIG_FILE="$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/install.sh" >/dev/null
[[ -f "$LIVE_ROOT/etc/systemd/system/onecloud-printer.service" ]] || fail "printer unit not installed"
[[ -f "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" ]] || fail "config not installed"
[[ ! -f "$LIVE_ROOT/etc/onecloud-printer/config" ]] || fail "legacy config path installed"
config_mode=$(stat -c '%a' "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf")
(( (8#$config_mode & 8#022) == 0 )) || fail "config is group/world writable: $config_mode"
if [[ -L "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" ]]; then fail "installed config is a symlink"; fi
[[ -f "$LIVE_ROOT/usr/local/lib/onecloud-printer/lib/common.sh" ]] || fail "common library not installed"
[[ -x "$LIVE_ROOT/usr/local/lib/onecloud-printer/print/cups-setup.sh" ]] || fail "print tool not installed"
[[ -x "$LIVE_ROOT/usr/local/lib/onecloud-printer/scan/scan-flat.sh" ]] || fail "scan tool not installed"
[[ -x "$LIVE_ROOT/usr/local/lib/onecloud-printer/network/ipp-status.sh" ]] || fail "network tool not installed"
[[ -f "$LIVE_ROOT/var/lib/onecloud-printer/install-state.txt" ]] || fail "install state missing"
grep -Fq 'AUTO_PRINT_TEST=0' "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" || fail "safe print default missing"
grep -Fq 'USB_WAIT_TIMEOUT=180' "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" || fail "USB timeout missing"
pass "install in fake root"


# Execute the real installed diagnostic; no stub is accepted.
OCP_ROOT="$LIVE_ROOT" ONECLOUD_CONFIG="$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" ONECLOUD_CONFIG_FILE="$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" ONECLOUD_LOG_TO_FILE=0 ONECLOUD_BOOT_ID_FILE="$TMP_ROOT/boot_id" ONECLOUD_DRY_RUN_REPORT="$TMP_ROOT/installed-diagnose.json" bash "$LIVE_ROOT/usr/local/lib/onecloud-printer/service-diagnose.sh" --dry-run > "$TMP_ROOT/installed-diagnose.out"
python3 - "$TMP_ROOT/installed-diagnose.json" <<'PY'
import json,sys
with open(sys.argv[1], encoding="utf-8") as f: doc=json.load(f)
assert doc["complete"] is True
assert doc["software_version"]
assert doc["items"]
PY
pass "installed diagnostic runs with installed common library"

# Installed config controls the installed service/diagnostic, not a second legacy path.
sed -i "s|^SOFTWARE_VERSION=.*|SOFTWARE_VERSION=installed-version|" "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf"
[[ $(grep -c "^SOFTWARE_VERSION=installed-version$" "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf") == 1 ]] || fail 'installed config update failed'
OCP_ROOT="$LIVE_ROOT" ONECLOUD_DRY_RUN_REPORT="$TMP_ROOT/installed-config-report.json" bash "$LIVE_ROOT/usr/local/lib/onecloud-printer/service-diagnose.sh" --dry-run >/dev/null
python3 - "$TMP_ROOT/installed-config-report.json" <<'PY'
import json,sys
with open(sys.argv[1], encoding="utf-8") as f: doc=json.load(f)
assert doc["software_version"] == "installed-version"
PY
pass "installed diagnostic reads the deployed config path"

# Refuse a redirected config directory even when the config file is absent.
REDIRECT_ROOT="$TMP_ROOT/redirect"
mkdir -p "$REDIRECT_ROOT/etc" "$TMP_ROOT/redirect-outside"
ln -s "$TMP_ROOT/redirect-outside" "$REDIRECT_ROOT/etc/onecloud-printer"
if OCP_ROOT="$REDIRECT_ROOT" OCP_SKIP_SYSTEMD=1 bash "$SERVICE_DIR/install.sh" > "$TMP_ROOT/redirect.log" 2>&1; then
    fail 'install accepted a redirected configuration directory'
fi
grep -Fq 'unsafe configuration directory' "$TMP_ROOT/redirect.log"
[[ -z $(find "$TMP_ROOT/redirect-outside" -mindepth 1 -print -quit) ]] || fail 'install wrote outside the target config directory'
pass 'install rejects a parent symlink before creating the config'

# Import consumes a validated snapshot and all installed entry points use the canonical path.
CUSTOM_ROOT="$TMP_ROOT/custom"
custom_config="$TMP_ROOT/custom.conf"
printf 'SOFTWARE_VERSION=custom-import\n' > "$custom_config"
OCP_ROOT="$CUSTOM_ROOT" OCP_CONFIG_FILE="$custom_config" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/install.sh" >/dev/null
cmp "$custom_config" "$CUSTOM_ROOT/etc/onecloud-printer/onecloud-printer.conf"
printf 'SOFTWARE_VERSION=changed-source\n' > "$custom_config"
OCP_ROOT="$CUSTOM_ROOT" ONECLOUD_DRY_RUN_REPORT="$TMP_ROOT/custom-report.json" \
    bash "$CUSTOM_ROOT/usr/local/lib/onecloud-printer/service-diagnose.sh" --dry-run >/dev/null
python3 - "$TMP_ROOT/custom-report.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding='utf-8') as stream:
    assert json.load(stream)['software_version'] == 'custom-import'
PY
if OCP_ROOT="$CUSTOM_ROOT" OCP_CONFIG_FILE="$custom_config" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/install.sh" > "$TMP_ROOT/custom-conflict.log" 2>&1; then
    fail 'install overwrote deployed settings with a different source'
fi
grep -Fq 'import differs from existing configuration' "$TMP_ROOT/custom-conflict.log"
grep -Fxq 'SOFTWARE_VERSION=custom-import' "$CUSTOM_ROOT/etc/onecloud-printer/onecloud-printer.conf"
pass 'custom config is imported into the canonical path; conflicting re-import is rejected'

# A deployment may have local helper files next to the managed scripts.
local_helper="$LIVE_ROOT/usr/local/lib/onecloud-printer/scan/local-hook.sh"
printf 'operator file\n' > "$local_helper"

# A missing root with a trailing newline must not select the installed target.
if OCP_ROOT="$LIVE_ROOT"$'\n' ONECLOUD_ROOT="$LIVE_ROOT" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/uninstall.sh" > "$TMP_ROOT/uninstall-root.log" 2>&1; then
    fail 'uninstall accepted a missing target root'
fi
assert_contains "$TMP_ROOT/uninstall-root.log" 'target root not found:'
assert_file "$LIVE_ROOT/etc/systemd/system/onecloud-printer.service"

# The root alias with a trailing slash must select the installed target.
env -u OCP_ROOT -u OCP_BACKUP_ROOT ONECLOUD_ROOT="$LIVE_ROOT/" OCP_SKIP_SYSTEMD=1 \
    bash "$SERVICE_DIR/uninstall.sh" >/dev/null
[[ ! -e "$LIVE_ROOT/etc/systemd/system/onecloud-printer.service" ]] || fail "project unit remained"
[[ -f "$preserved_unit" ]] || fail "uninstall removed pre-existing system unit"
[[ ! -e "$LIVE_ROOT/usr/local/lib/onecloud-printer/scan/scan-adf.sh" ]] || fail 'uninstall left a managed helper installed'
assert_contains "$local_helper" 'operator file'
[[ -f "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" ]] || fail "uninstall removed preserved config"
[[ -d "$LIVE_ROOT/var/lib/onecloud-printer/backup" ]] || fail "uninstall removed backup"
grep -Fq 'system_packages_removed=NONE' "$LIVE_ROOT/var/lib/onecloud-printer/reports/"uninstall-*.txt || fail "uninstall report incorrect"
for service_config in "${preserved_configs[@]}"; do
    grep -Fxq "existing $service_config" "$LIVE_ROOT/etc/$service_config" || fail "original config changed: $service_config"
done
guidance=("$LIVE_ROOT/var/lib/onecloud-printer/reports/"restore-guidance-*.txt)
verify_command=$(sed -n 's/^verify_command=//p' "${guidance[0]}")
restore_command=$(sed -n 's/^restore_command=//p' "${guidance[0]}")
(cd "$TMP_ROOT" && bash -c "$verify_command" && bash -c "$restore_command") >/dev/null
cmp "$SERVICE_DIR/onecloud-scan.service" "$LIVE_ROOT/etc/systemd/system/onecloud-scan.service"
assert_contains "$LIVE_ROOT/etc/onecloud-printer/onecloud-printer.conf" 'SOFTWARE_VERSION=installed-version'
for unit in "${network_scan_units[@]}"; do
    grep -Fxq "existing $unit" "$LIVE_ROOT/etc/systemd/system/$unit" || fail "external unit changed: $unit"
done
preuninstall=("$LIVE_ROOT/var/lib/onecloud-printer/backup/"*-pre-uninstall-*)
assert_contains "${preuninstall[0]}/package-state.txt" 'package_manager=NOT_AVAILABLE'
for path in "${network_scan_units[@]}" "${preserved_configs[@]}"; do
    assert_not_contains "${preuninstall[0]}/MANIFEST.sha256" "$path"
done
pass 'install, uninstall and restore preserve external network scan configuration and units'

mkdir -p "$TMP_ROOT/incomplete"
cp -a -- "$PROJECT_ROOT/src" "$PROJECT_ROOT/config" "$SERVICE_DIR" "$TMP_ROOT/incomplete/"
rm -- "$TMP_ROOT/incomplete/install/restore.sh"
if OCP_ROOT="$TMP_ROOT/incomplete-target" OCP_SKIP_SYSTEMD=1 bash "$TMP_ROOT/incomplete/install/install.sh" > "$TMP_ROOT/incomplete.log" 2>&1; then
    fail 'install accepted missing restore helper'
fi
assert_contains "$TMP_ROOT/incomplete.log" 'required project file missing:'
assert_contains "$TMP_ROOT/incomplete.log" '/install/restore.sh'
[[ ! -e "$TMP_ROOT/incomplete-target" ]] || fail 'install touched the target with a missing helper'
pass 'install preflights the restore helper before touching the target'

printf 'all install/lifecycle tests passed\n'
