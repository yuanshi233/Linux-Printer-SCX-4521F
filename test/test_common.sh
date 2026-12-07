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

cat > "$TMP/test.conf" <<EOF
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
USB_WAIT_TIMEOUT=180
RETRY_MAX_ATTEMPTS=3
RETRY_BASE_DELAY_SECONDS=2
RETRY_MAX_DELAY_SECONDS=30
LOG_DIR=$TMP/log
REPORT_DIR=$TMP/reports
STATUS_FILE=$TMP/status.json
BACKUP_DIR=$TMP/backup
SOFTWARE_VERSION=test-version
EOF

ONECLOUD_CONFIG="$TMP/test.conf" ONECLOUD_LOG_TO_FILE=0 load_config
assert_eq "$USB_WAIT_TIMEOUT" 180
assert_eq "$AUTO_PRINT_TEST" 0
assert_eq "$AUTO_SCAN_TEST" 0
assert_eq "$AUTO_ADF_TEST" 0
assert_eq "$REPORT_DIR" "$TMP/reports"

# Strict parser: precedence, unknown/duplicate/illegal values, symlink and mode.
cat > "$TMP/precedence.conf" <<EOF
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
LOG_DIR=$TMP/log-file
REPORT_DIR=$TMP/reports-file
STATUS_FILE=$TMP/status-file.json
BACKUP_DIR=$TMP/backup-file
EOF
ONECLOUD_CONFIG="$TMP/precedence.conf" AUTO_PRINT_TEST=1 bash -c 'source "$0"; load_config' "$ROOT/src/lib/common.sh"
result=$(ONECLOUD_CONFIG="$TMP/precedence.conf" AUTO_PRINT_TEST=1 bash -c 'source "$0"; load_config; printf "%s|%s" "$AUTO_PRINT_TEST" "$LOG_DIR"' "$ROOT/src/lib/common.sh")
[[ $result == "1|$TMP/log-file" ]] || fail "precedence mismatch: $result"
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
    bash -c 'source "$0"; load_config; printf "%s" "$LOG_DIR"' "$ROOT/src/lib/common.sh")
assert_eq "$result" "$TMP/log-file"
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

pass 'config defaults and file loading'

export LOG_DIR="$TMP/env-log"
ONECLOUD_CONFIG="$TMP/test.conf" ONECLOUD_LOG_TO_FILE=0 load_config
assert_eq "$LOG_DIR" "$TMP/env-log"
unset LOG_DIR
pass 'environment overrides config file'

printf 'boot-from-test\n' > "$TMP/boot_id"
ONECLOUD_BOOT_ID_FILE="$TMP/boot_id" get_boot_id > "$TMP/boot.out"
assert_eq "$(cat "$TMP/boot.out")" boot-from-test
pass 'boot_id helper'

mkdir -p "$TMP/reports"
STATUS_FILE="$TMP/status.json" write_status_json '{"status":"PASS"}'
assert_file_contains "$STATUS_FILE" '"status":"PASS"'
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
find "$TMP/reports" -name '*.partial.*' -print -quit | grep -q . || fail 'partial copy not retained'
find "$TMP/reports" -name 'recovered-*.json' -print -quit | grep -q . || fail 'orphan marker missing'
printf 'keep service data\n' > "$TMP/reports/other.json"
cp -a "$TMP/reports" "$TMP/reports-first"
REPORT_DIR="$TMP/reports" recover_incomplete_reports
# The unrelated JSON and the first run's markers stay byte-for-byte intact.
diff -r "$TMP/reports-first" "$TMP/reports" || fail 'recovery is not idempotent'
grep -Fxq 'keep service data' "$TMP/reports/other.json" || fail 'unrelated file modified'
pass 'recovery is idempotent and retains other reports'

# Public service helpers: stable JSON status and bounded USB wait.
export ONECLOUD_STATUS_DIR="$TMP/status-d"
export ONECLOUD_LOG_TO_FILE=0
REPORT_DIR="$TMP/reports"
write_status printer DETECTED 'quote="ok"'
python3 - "$TMP/status-d/printer.json" <<'PY_STATUS'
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
