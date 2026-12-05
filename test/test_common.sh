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