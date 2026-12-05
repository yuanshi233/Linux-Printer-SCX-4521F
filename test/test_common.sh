#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'chmod -R u+w -- "$TMP" 2>/dev/null || true; rm -rf -- "$TMP"' EXIT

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

ln -s "$TMP/precedence.conf" "$TMP/link.conf"
if bash -c 'source "$0"; EUID=0; config_is_trusted_root_scope "$1"' "$ROOT/src/lib/common.sh" "$TMP/link.conf" 2>/dev/null; then fail 'symlink config accepted by root trust check'; fi
pass 'symlink config rejected under root scope'

# Root privileges are required to verify ownership and permission boundaries.
# Run real UID 0 checks in a user namespace; environment shims are not trust.
if unshare -r true 2>/dev/null; then
    cfg="$TMP/unsafe-mode.conf"
    printf 'AUTO_PRINT_TEST=0\n' > "$cfg"
    chmod 0640 "$cfg"
    unshare -r bash -c 'source "$0"; ONECLOUD_CONFIG="$1"; load_config' "$ROOT/src/lib/common.sh" "$cfg" || fail 'safe root-owned config rejected'
    chmod 0660 "$cfg"
    if unshare -r bash -c 'source "$0"; ONECLOUD_CONFIG="$1"; load_config' "$ROOT/src/lib/common.sh" "$cfg" 2>/dev/null; then
        fail 'root accepted group-writable config'
    fi
    chmod 0640 "$cfg"
    pass 'root permission boundary rejects group-writable config'
    # Backup first, then make it non-root-owned and reject it.
    cfg_owner="$TMP/owner.conf"
    printf 'AUTO_PRINT_TEST=0\n' > "$cfg_owner"
    if chown 65534:65534 "$cfg_owner" 2>/dev/null; then
        if unshare -r bash -c 'source "$0"; ONECLOUD_CONFIG="$1"; load_config' "$ROOT/src/lib/common.sh" "$cfg_owner" 2>/dev/null; then
            fail 'root accepted non-root-owned config'
        fi
        pass 'root ownership boundary rejects non-root-owned config'
    else
        printf 'SKIP root ownership boundary (chown unavailable)\n'
    fi
else
    printf 'SKIP root permission boundary (unshare unavailable)\n'
fi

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

REPORT="$TMP/reports/complete.json"
atomic_write_json "$REPORT" '{"report_id":"id","complete":true}'
assert_file_contains "$REPORT" '"complete":true'
report_is_complete "$REPORT" || fail 'complete report rejected'
pass 'atomic complete report write'

printf '{"report_id":"broken","complete":false' > "$TMP/reports/interrupted.json"
printf '{"report_id":"orphan"' > "$TMP/reports/.phase0.tmp.orphan"
REPORT_DIR="$TMP/reports" recover_incomplete_reports
report_is_complete "$TMP/reports/complete.json" || fail 'complete report was modified'
assert_file_contains "$TMP/reports/interrupted.json" '"incomplete_marker": true'
find "$TMP/reports" -name '*.partial.*' -print -quit | grep -q . || fail 'partial copy not retained'
find "$TMP/reports" -name 'recovered-*.json' -print -quit | grep -q . || fail 'orphan marker missing'
pass 'previous incomplete report and orphan temp are marked INCOMPLETE'

printf 'All common tests passed.\n'