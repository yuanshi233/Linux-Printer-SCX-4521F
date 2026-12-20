#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP_ROOT=$(mktemp -d)
TMP="$TMP_ROOT/private"
mkdir -p "$TMP"
chmod 0700 "$TMP"
trap 'chmod -R u+w -- "$TMP" 2>/dev/null || true; rm -rf -- "$TMP_ROOT"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_eq() { [[ $1 == "$2" ]] || fail "expected [$2], got [$1]"; }
assert_file_contains() { grep -Fq -- "$2" "$1" || fail "missing [$2] in $1"; }

# shellcheck source=../src/lib/common.sh
. "$ROOT/src/lib/common.sh"

for state in "${ONECLOUD_DIAGNOSTIC_STATES[@]}"; do
    validate_state "$state" || fail "state rejected: $state"
done
if validate_state BOGUS >/dev/null 2>&1; then
    fail 'BOGUS state accepted'
fi
pass 'seven diagnostic states validate'

export OCP_ROOT="$TMP/root"
state="$OCP_ROOT/var/lib/onecloud-printer"
logs="$OCP_ROOT/var/log/onecloud-printer"
result=$(bash -e -c 'source "$0"; load_config; printf "%s\n" "$LOG_DIR" "$REPORT_DIR" "$STATUS_FILE" "$BACKUP_DIR"' "$ROOT/src/lib/common.sh")
assert_eq "$result" "$(printf '%s\n' "$logs" "$state/reports" "$state/status.json" "$state/backup")"
pass 'default paths resolve to the sandbox writable roots'

cat > "$TMP/test.conf" <<'EOF'
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
USB_WAIT_TIMEOUT=180
RETRY_MAX_ATTEMPTS=3
RETRY_BASE_DELAY_SECONDS=2
RETRY_MAX_DELAY_SECONDS=30
LOG_DIR=/var/log/onecloud-printer/worker
REPORT_DIR=/var/lib/onecloud-printer/site/reports
STATUS_FILE=/var/lib/onecloud-printer/site/status.json
BACKUP_DIR=/var/lib/onecloud-printer/site/backup
SOFTWARE_VERSION=test-version
EOF

ONECLOUD_CONFIG="$TMP/test.conf" ONECLOUD_LOG_TO_FILE=0 load_config
assert_eq "$USB_WAIT_TIMEOUT" 180
assert_eq "$AUTO_PRINT_TEST" 0
assert_eq "$AUTO_SCAN_TEST" 0
assert_eq "$AUTO_ADF_TEST" 0
assert_eq "$LOG_DIR" "$logs/worker"
assert_eq "$REPORT_DIR" "$state/site/reports"
assert_eq "$STATUS_FILE" "$state/site/status.json"
assert_eq "$BACKUP_DIR" "$state/site/backup"
pass 'all four settings allow descendants of their sandbox writable roots'

# Strict parser: precedence, unknown/duplicate/illegal values, symlink and mode.
cat > "$TMP/precedence.conf" <<'EOF'
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
LOG_DIR=/var/log/onecloud-printer/log-file
EOF
ONECLOUD_CONFIG="$TMP/precedence.conf" AUTO_PRINT_TEST=1 bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh"
result=$(ONECLOUD_CONFIG="$TMP/precedence.conf" AUTO_PRINT_TEST=1 bash -e -c 'source "$0"; load_config; printf "%s|%s" "$AUTO_PRINT_TEST" "$LOG_DIR"' "$ROOT/src/lib/common.sh")
[[ $result == "1|$logs/log-file" ]] || fail "precedence mismatch: $result"
pass 'config precedence is defaults < file < environment'

cat > "$TMP/unknown.conf" <<EOF
UNKNOWN_KEY=1
EOF
if ONECLOUD_CONFIG="$TMP/unknown.conf" bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then fail 'unknown key accepted'; fi
cat > "$TMP/duplicate.conf" <<EOF
AUTO_PRINT_TEST=0
AUTO_PRINT_TEST=1
EOF
if ONECLOUD_CONFIG="$TMP/duplicate.conf" bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then fail 'duplicate key accepted'; fi
cat > "$TMP/injection.conf" <<EOF
AUTO_PRINT_TEST=\$(touch "$TMP/injected")
EOF
if ONECLOUD_CONFIG="$TMP/injection.conf" bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then fail 'command injection accepted'; fi
[[ ! -e "$TMP/injected" ]] || fail 'config was executed'
pass 'unknown, duplicate, and executable config values are rejected'

expect_rejected_config() {
    if OCP_CONFIG_FILE="$1" bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then
        fail "untrusted config accepted: $1"
    fi
}

ln -s "$TMP/precedence.conf" "$TMP/link.conf"
ln -s "$TMP" "$TMP_ROOT/parent-link"
expect_rejected_config "$TMP/link.conf"
expect_rejected_config "$TMP_ROOT/parent-link/precedence.conf"
mkdir "$TMP/shared"
cp "$TMP/precedence.conf" "$TMP/shared/config"
chmod 0777 "$TMP/shared"
expect_rejected_config "$TMP/shared/config"
chmod 0660 "$TMP/precedence.conf"
expect_rejected_config "$TMP/precedence.conf"
chmod 0640 "$TMP/precedence.conf"
pass 'file and directory symlinks and group/world writable paths rejected'

if (( EUID == 0 )); then
    cp "$TMP/precedence.conf" "$TMP/owner.conf"
    chown 65534:65534 "$TMP/owner.conf"
    expect_rejected_config "$TMP/owner.conf"
    mkdir "$TMP/foreign-owner"
    cp "$TMP/precedence.conf" "$TMP/foreign-owner/config"
    chown 65534:65534 "$TMP/foreign-owner"
    expect_rejected_config "$TMP/foreign-owner/config"
    pass 'root rejects non-root-owned config and parent'
else
    printf 'SKIP root ownership boundary (requires UID 0)\n'
fi

result=$(OCP_CONFIG_FILE="$TMP/precedence.conf" ONECLOUD_CONFIG="$TMP/unknown.conf" ONECLOUD_CONFIG_FILE="$TMP/duplicate.conf" \
    bash -e -c 'source "$0"; load_config; printf "%s" "$LOG_DIR"' "$ROOT/src/lib/common.sh")
assert_eq "$result" "$logs/log-file"
pass 'OCP_CONFIG_FILE takes precedence over both legacy path variables'

# Replace the pathname immediately after reading the opened file. The
# instrumented interpreter runs the production reader with one deterministic swap.
cp "$TMP/precedence.conf" "$TMP/race.conf"
printf 'SOFTWARE_VERSION=replacement\n' > "$TMP/race.conf.replacement"
mkdir "$TMP/bin"
export REAL_PYTHON
REAL_PYTHON=$(command -v python3)
cat > "$TMP/bin/python3" <<'RACE_SH'
#!/usr/bin/env bash
exec "$REAL_PYTHON" -I -c '
import os, sys
from unittest.mock import patch
real_stat = os.stat

def replace_before_stat(path, *args, **kwargs):
    if path == "race.conf" and kwargs.get("follow_symlinks") is False:
        os.replace(sys.argv[1] + ".replacement", sys.argv[1])
    return real_stat(path, *args, **kwargs)

with patch("os.stat", replace_before_stat):
    exec(compile(sys.stdin.buffer.read(), "<config reader>", "exec"))
' "$3" "$4"
RACE_SH
chmod 0755 "$TMP/bin/python3"
if PATH="$TMP/bin:$PATH" OCP_CONFIG_FILE="$TMP/race.conf" \
    bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2> "$TMP/race-error"; then
    fail 'configuration replacement was accepted'
fi
assert_file_contains "$TMP/race-error" 'config changed during read'
assert_file_contains "$TMP/race.conf" 'SOFTWARE_VERSION=replacement'
pass 'configuration replacement during a pinned read is rejected'

# Test outside paths, prefix collisions, dot components, symlinks and file type.
reject_writable_file_setting() {
    printf '%s=%s\n' "$1" "$2" > "$TMP/bad-runtime-path.conf"
    expect_rejected_config "$TMP/bad-runtime-path.conf"
}

for key in LOG_DIR REPORT_DIR STATUS_FILE BACKUP_DIR; do
    reject_writable_file_setting "$key" /srv/onecloud/outside
    reject_writable_file_setting "$key" /var/lib/onecloud-printer-other/outside
    if env "${key}=$TMP/outside" OCP_CONFIG_FILE="$TMP/precedence.conf" \
        bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then
        fail "environment override escaped the sandbox: $key"
    fi
done
reject_writable_file_setting LOG_DIR /var/lib/onecloud-printer/log
reject_writable_file_setting LOG_DIR /var/log/onecloud-printer-other/log
reject_writable_file_setting REPORT_DIR /var/log/onecloud-printer/reports
reject_writable_file_setting REPORT_DIR /var/lib/onecloud-printer/a/../reports
reject_writable_file_setting BACKUP_DIR /var/lib/onecloud-printer/./backup
reject_writable_file_setting BACKUP_DIR /var/lib/onecloud-printer//backup
pass 'file and environment settings reject paths outside their own roots and traversal'

mkdir -p "$state/inside" "$logs" "$TMP/outside"
ln -s "$TMP/outside" "$state/escape"
ln -s inside "$state/inside-link"
ln -s "$TMP/missing" "$logs/dangling"
ln -s "$TMP/outside/status.json" "$state/status-link.json"
reject_writable_file_setting REPORT_DIR /var/lib/onecloud-printer/escape/reports
reject_writable_file_setting BACKUP_DIR /var/lib/onecloud-printer/inside-link
reject_writable_file_setting LOG_DIR /var/log/onecloud-printer/dangling
reject_writable_file_setting STATUS_FILE /var/lib/onecloud-printer/status-link.json
reject_writable_file_setting STATUS_FILE /var/lib/onecloud-printer/inside
chmod 0777 "$state/inside"
reject_writable_file_setting REPORT_DIR /var/lib/onecloud-printer/inside/reports
chmod 0755 "$state/inside"
if REPORT_DIR="$state/escape/reports" OCP_CONFIG_FILE="$TMP/precedence.conf" \
    bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh" 2>/dev/null; then
    fail 'symlink in effective environment path was accepted'
fi
[[ ! -e $TMP/outside/reports ]] || fail 'rejected path was modified'
pass 'writable paths reject symlinks, unsafe parents and a directory used as status file'

result=$(OCP_CONFIG_FILE="$TMP/test.conf" LOG_DIR="$logs/env-log" \
    bash -e -c 'source "$0"; load_config; printf "%s" "$LOG_DIR"' "$ROOT/src/lib/common.sh")
assert_eq "$result" "$logs/env-log"
pass 'a valid environment path overrides the file path'

printf 'boot-from-test\n' > "$TMP/boot_id"
ONECLOUD_BOOT_ID_FILE="$TMP/boot_id" get_boot_id > "$TMP/boot.out"
assert_eq "$(cat "$TMP/boot.out")" boot-from-test
pass 'boot_id helper'

mkdir -p "$TMP/reports"
export STATUS_FILE="$TMP/status.json"
write_phase0_status id time boot version COMPLETED COMPLETED DETECTED
assert_file_contains "$STATUS_FILE" '"overall_phase0_status": "COMPLETED"'
cp -- "$STATUS_FILE" "$TMP/status.before"
if write_phase0_status id time boot version COMPLETED COMPLETED PENDING || [[ $? != 2 ]]; then
    fail 'inconsistent Phase 0 summary accepted'
fi
if write_phase0_status id time boot version PASS COMPLETED DETECTED || [[ $? != 2 ]]; then
    fail 'item status accepted as a Phase 0 completion state'
fi
cmp -- "$STATUS_FILE" "$TMP/status.before" || fail 'invalid summary replaced status'
leftover=$(find "$TMP" -name '.status.json.tmp.*' -print -quit)
[[ -z $leftover ]] || fail 'status temp remains'
pass 'atomic status write replaces target without temp residue'

(
    mkdir "$TMP/not-a-json-file"
    if atomic_write_json "$TMP/not-a-json-file" '{}'; then fail 'JSON published into a directory target'; fi
    [[ -z $(find "$TMP/not-a-json-file" -mindepth 1 -print -quit) ]] || fail 'temporary file was moved into target'
    python3() { return 1; }
    sync() { return 0; }
    if atomic_write_json "$TMP/unflushed.json" '{}'; then fail 'invalid durability success'; fi
    [[ ! -e $TMP/unflushed.json ]] || fail 'published after failed sync'
)
pass 'JSON rejects directory targets and propagates sync failures'

REPORT="$TMP/reports/complete.json"
atomic_write_json "$REPORT" '{"report_id":"id","complete":true}'
assert_file_contains "$REPORT" '"complete":true'
report_is_complete "$REPORT" || fail 'complete report rejected'
pass 'atomic complete report write'

printf '{"report_id":"broken","complete":false' > "$TMP/reports/phase0-interrupted.json"
printf '{"report_id":"orphan"' > "$TMP/reports/.phase0.tmp.fixture"
REPORT_DIR="$TMP/reports" recover_incomplete_reports
report_is_complete "$TMP/reports/complete.json" || fail 'complete report was modified'
assert_file_contains "$TMP/reports/phase0-interrupted.json" '"incomplete_marker": true'
[[ -n $(find "$TMP/reports" -name '*.partial.*' -print -quit) ]] || fail 'partial copy not retained'
[[ -n $(find "$TMP/reports" -name 'recovered-*.json' -print -quit) ]] || fail 'orphan marker missing'
printf 'keep service data\n' > "$TMP/reports/other.json"
cp -a "$TMP/reports" "$TMP/reports-first"
REPORT_DIR="$TMP/reports" recover_incomplete_reports
# The unrelated JSON and the first run's markers stay byte-for-byte intact.
diff -r "$TMP/reports-first" "$TMP/reports" || fail 'recovery is not idempotent'
grep -Fxq 'keep service data' "$TMP/reports/other.json" || fail 'unrelated file modified'
pass 'recovery is idempotent and retains other reports'

# Public service helpers: stable JSON status and bounded USB wait.
REPORT_DIR="$TMP/reports"
ONECLOUD_STATUS_DIR="$TMP/status-d" ONECLOUD_LOG_FILE="$TMP/alternate.log" \
    LOG_FILE="$logs/printer.log" write_status printer DETECTED 'quote="ok"'
[[ ! -e $TMP/status-d && ! -e $TMP/alternate.log ]] || fail 'obsolete output environment overrides were honored'
assert_file_contains "$logs/printer.log" 'printer DETECTED'
export ONECLOUD_LOG_TO_FILE=0
python3 - "$state/status.d/printer.json" <<'PY_STATUS'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    doc=json.load(f)
assert doc["component"] == "printer"
assert doc["status"] == "DETECTED"
assert doc["detail"] == 'quote="ok"'
assert doc["boot_id"]
assert doc["report_id"]
PY_STATUS
mkdir -p "$TMP/usb-present/1-1"
printf '04e8\r\n' > "$TMP/usb-present/1-1/idVendor"
printf '3419\r\n' > "$TMP/usb-present/1-1/idProduct"
USB_SYSFS_ROOT="$TMP/usb-present" USB_WAIT_TIMEOUT=1 RETRY_MAX_ATTEMPTS=2 RETRY_BASE_DELAY_SECONDS=0 RETRY_MAX_DELAY_SECONDS=0 wait_for_usb 04e8 3419
pass 'write_status emits escaped component JSON and bounded USB wait detects a fixture'

(
    count=0
    usb_target_present() { count=$((count + 1)); return 1; }
    if USB_WAIT_TIMEOUT=3600 RETRY_MAX_ATTEMPTS=3 RETRY_BASE_DELAY_SECONDS=0 RETRY_MAX_DELAY_SECONDS=0 wait_for_usb; then
        fail 'missing USB unexpectedly detected'
    fi
    assert_eq "$count" 3
    count=0
    sleep() { SECONDS=$((SECONDS + $1)); }
    if USB_WAIT_TIMEOUT=1 RETRY_MAX_ATTEMPTS=10 RETRY_BASE_DELAY_SECONDS=2 RETRY_MAX_DELAY_SECONDS=4 wait_for_usb; then
        fail 'missing USB unexpectedly detected before deadline'
    fi
    assert_eq "$count" 1
)
pass 'USB retries stop at the attempt cap or the deadline'

printf 'All common tests passed.\n'
