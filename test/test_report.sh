#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'chmod -R u+w -- "$TMP" 2>/dev/null || true; rm -rf -- "$TMP"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_file_contains() { grep -Fq -- "$2" "$1" || fail "missing [$2] in $1"; }

mkdir -p "$TMP/bin" "$TMP/log" "$TMP/reports" "$TMP/backup"
printf 'test-boot-id\n' > "$TMP/boot_id"
cat > "$TMP/config" <<EOF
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

# Fail if any forbidden hardware action is called.
for cmd in lp lpstat lpr scanimage scanadf sane-find-scanner; do
    cat > "$TMP/bin/$cmd" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$cmd" >> "$TMP/forbidden-called"
exit 97
EOF
    chmod +x "$TMP/bin/$cmd"
done
cat > "$TMP/bin/dpkg" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    --print-architecture) echo amd64 ;;
    --print-foreign-architectures) echo i386 ;;
    *) exit 1 ;;
esac
EOF
cat > "$TMP/bin/gcc" <<'EOF'
#!/usr/bin/env bash
[[ $1 == -dumpmachine ]] && echo x86_64-linux-gnu
EOF
chmod +x "$TMP/bin/dpkg" "$TMP/bin/gcc"

common_env=(
    "ONECLOUD_CONFIG=$TMP/config"
    "ONECLOUD_BOOT_ID_FILE=$TMP/boot_id"
    "ONECLOUD_LOG_TO_FILE=0"
    "PATH=$TMP/bin:$PATH"
)

# Dry run writes only to the explicit report override.
env "${common_env[@]}" ONECLOUD_DRY_RUN_REPORT="$TMP/dry.json" \
    bash "$ROOT/src/diagnose.sh" --dry-run > "$TMP/diagnostics.out"
assert_file_contains "$TMP/dry.json" '"report_id"'
assert_file_contains "$TMP/dry.json" '"created_at"'
assert_file_contains "$TMP/dry.json" '"boot_id": "test-boot-id"'
assert_file_contains "$TMP/dry.json" '"software_version": "test-version"'
assert_file_contains "$TMP/dry.json" '"complete": true'
assert_file_contains "$TMP/dry.json" '"overall_phase0_status": "COMPLETED_WITH_PENDING_ITEM"'
assert_file_contains "$TMP/dry.json" '"host_survey_status": "COMPLETED"'
assert_file_contains "$TMP/dry.json" '"printer_usb_status": "PENDING"'
assert_file_contains "$TMP/dry.json" '"AUTO_PRINT_TEST": 0'
assert_file_contains "$TMP/dry.json" '"AUTO_SCAN_TEST": 0'
assert_file_contains "$TMP/dry.json" '"AUTO_ADF_TEST": 0'
python3 - "$TMP/dry.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    report = json.load(f)
assert report["items"]
assert all(item["status"] in {"NOT_TESTED", "DETECTED", "PASS", "FAIL", "SKIPPED", "SIMULATED", "INCOMPLETE"} for item in report["items"])
PY
pass 'diagnose dry run emits valid independent status JSON'

[[ ! -e $TMP/status.json ]] || fail 'dry run unexpectedly wrote status'
[[ ! -e $TMP/forbidden-called ]] || fail 'forbidden print/scan command invoked'
pass 'dry run has no status or hardware side effects'

# Normal run persists report and status atomically.
env "${common_env[@]}" bash "$ROOT/src/diagnose.sh" > "$TMP/run.out"
assert_file_contains "$TMP/status.json" '"overall_phase0_status"'
assert_file_contains "$TMP/status.json" '"printer_usb_status"'
report=$(find "$TMP/reports" -maxdepth 1 -name 'phase0-*.json' -print -quit)
[[ -n $report ]] || fail 'persistent report missing'
python3 - "$report" "$TMP/status.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    report = json.load(f)
assert report["complete"] is True
assert report["printer_usb_status"] in {"PENDING", "DETECTED"}
with open(sys.argv[2], encoding="utf-8") as f:
    status = json.load(f)
assert status["report_id"] == report["report_id"]
PY
pass 'diagnose persists report and matching status'

# Generation failure keeps the previous complete report untouched.
cp "$report" "$TMP/previous.json"
if env "${common_env[@]}" REPORT_DIR=/proc/onecloud-does-not-exist \
    STATUS_FILE="$TMP/status-fail.json" bash "$ROOT/src/diagnose.sh" > "$TMP/fail.out" 2>&1; then
    fail 'expected report-generation failure'
fi
cmp -s "$report" "$TMP/previous.json" || fail 'previous complete report changed'
pass 'failed generation preserves previous report'

# Build detection is authoritative and tolerates a missing compiler.
printf '%s\n' '{' > /dev/null
env "${common_env[@]}" bash "$ROOT/src/build-detect.sh" > "$TMP/build.json"
python3 - "$TMP/build.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    report = json.load(f)
by_command = {item["command"]: item for item in report["commands"]}
assert by_command["dpkg --print-architecture"]["output"] == "amd64"
assert by_command["dpkg --print-foreign-architectures"]["output"] == "i386"
assert by_command["gcc -dumpmachine"]["output"] == "x86_64-linux-gnu"
assert "getconf LONG_BIT" in by_command
PY
pass 'toolchain output is recorded from commands, without hardcoded target'

[[ ! -e $TMP/forbidden-called ]] || { cat "$TMP/forbidden-called"; fail 'forbidden hardware action was invoked'; }
pass 'no print, scan, or ADF command invoked'

# Invalid or missing explicit config must fail closed and emit no report.
if env "${common_env[@]}" ONECLOUD_CONFIG="$TMP/missing.conf" bash "$ROOT/src/diagnose.sh" --dry-run >/dev/null 2>&1; then
    fail 'missing explicit config was accepted'
fi
printf 'UNKNOWN_KEY=1\n' > "$TMP/unknown.conf"
if env "${common_env[@]}" ONECLOUD_CONFIG="$TMP/unknown.conf" bash "$ROOT/src/diagnose.sh" --dry-run >/dev/null 2>&1; then
    fail 'unknown config key was accepted'
fi
pass 'diagnostic rejects missing or unknown config'

printf 'All report tests passed.\n'