#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_file_contains() { grep -Fq -- "$2" "$1" || fail "missing [$2] in $1"; }

state="$TMP/root/var/lib/onecloud-printer"
mkdir -p "$TMP/bin" "$TMP/usb-empty" "$TMP/usb" "$TMP/usb-device"
printf '04e8\n' > "$TMP/usb-device/idVendor"
printf '3419\n' > "$TMP/usb-device/idProduct"
ln -s ../usb-device "$TMP/usb/1-1"
export OCP_USB_SYSFS_ROOT="$TMP/usb-empty"
printf 'test-boot-id\n' > "$TMP/boot_id"
cat > "$TMP/config" <<'EOF'
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
USB_WAIT_TIMEOUT=180
RETRY_MAX_ATTEMPTS=3
RETRY_BASE_DELAY_SECONDS=2
RETRY_MAX_DELAY_SECONDS=30
LOG_DIR=/var/log/onecloud-printer
REPORT_DIR=/var/lib/onecloud-printer/reports
STATUS_FILE=/var/lib/onecloud-printer/status.json
BACKUP_DIR=/var/lib/onecloud-printer/backup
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
cat > "$TMP/bin/uname" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    -m)
        printf '%s' 'quote=" backslash=\ literal=\t C0=' >&2
        for ((byte = 1; byte <= 31; byte++)); do
            printf -v octal '%03o' "$byte"
            printf '%b' '\0'"$octal" >&2
        done
        printf '\000\377 end\n' >&2
        exit 23
        ;;
    -r) printf 'fixture-kernel\n' ;;
    -n) printf 'fixture-host\n' ;;
esac
EOF
cat > "$TMP/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf 'inactive\n'
exit 3
EOF
chmod +x "$TMP/bin/dpkg" "$TMP/bin/gcc" "$TMP/bin/uname" "$TMP/bin/systemctl"

common_env=(
    "OCP_ROOT=$TMP/root"
    "ONECLOUD_CONFIG=$TMP/config"
    "ONECLOUD_BOOT_ID_FILE=$TMP/boot_id"
    "ONECLOUD_LOG_TO_FILE=0"
    "USB_SYSFS_ROOT=$TMP/usb"
    "PATH=$TMP/bin:$PATH"
)

run_diagnose() {
    env "${common_env[@]}" bash "$ROOT/src/diagnose.sh" "$@"
}

# Dry run writes only to the explicit report override.
ONECLOUD_DRY_RUN_REPORT="$TMP/dry.json" run_diagnose --dry-run > "$TMP/diagnostics.out"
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
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    report = json.load(handle)
items = report["items"]
id_list = [item["id"] for item in items]
assert len(id_list) == len(set(id_list)), f"duplicate item ids: {id_list}"
assert all(item["status"] in {"NOT_TESTED", "DETECTED", "PASS", "FAIL", "SKIPPED", "SIMULATED", "INCOMPLETE"} for item in items)
assert all(set(item) == {"id", "label", "status", "detail"} for item in items)
by_id = {item["id"]: item for item in items}
assert set(by_id) == {
    "cpu_arch", "cpu_model", "memory", "storage", "usb_controllers", "usb_devices",
    "usb_printer", "os_release", "kernel", "network_interfaces", "cups_installed",
    "sane_installed", "avahi_installed", "cups_active", "saned_active", "avahi_active",
    "airsaned_active", "saned_socket_active",
}
assert by_id["cpu_arch"]["status"] == "FAIL"
expected = r'quote=" backslash=\ literal=\t C0=' + "".join(map(chr, range(1, 32))) + "\0\ufffd end"
assert by_id["cpu_arch"]["detail"] == expected, repr(by_id["cpu_arch"]["detail"])
assert by_id["kernel"]["status"] == "DETECTED"
assert by_id["kernel"]["detail"] == "fixture-kernel"
assert by_id["usb_controllers"]["status"] == "FAIL"
assert by_id["usb_devices"]["status"] == "FAIL"
assert by_id["usb_printer"]["status"] == "FAIL"
assert by_id["usb_printer"]["detail"] == "no-output"
PY
pass 'dry run preserves all item states and round-trips C0 and sanitizes malformed UTF-8; the new USB root wins'

[[ ! -e $state/status.json ]] || fail 'dry run unexpectedly wrote status'
[[ ! -e $TMP/forbidden-called ]] || fail 'forbidden print/scan command invoked'
pass 'dry run has no status or hardware side effects'

# Normal run persists report and status atomically, using the legacy USB root.
OCP_USB_SYSFS_ROOT='' run_diagnose > "$TMP/run.out"
assert_file_contains "$state/status.json" '"overall_phase0_status"'
assert_file_contains "$state/status.json" '"printer_usb_status"'
report=$(find "$state/reports" -maxdepth 1 -name 'phase0-*.json' -print -quit)
[[ -n $report ]] || fail 'persistent report missing'
python3 - "$report" "$state/status.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    report = json.load(f)
assert report["complete"] is True
assert report["printer_usb_status"] == "DETECTED"
assert report["overall_phase0_status"] == "COMPLETED"
by_id = {item["id"]: item for item in report["items"]}
for item_id in ("usb_controllers", "usb_devices", "usb_printer"):
    assert by_id[item_id]["status"] == "DETECTED"
assert by_id["usb_printer"]["detail"] == "04e8:3419"
with open(sys.argv[2], encoding="utf-8") as f:
    status = json.load(f)
assert status["report_id"] == report["report_id"]
assert status["printer_usb_status"] == report["printer_usb_status"]
assert status["overall_phase0_status"] == report["overall_phase0_status"]
PY
pass 'diagnose persists report and matching status'

(
    flock -n 9 || fail 'could not lock fixture report directory'
    rc=0
    run_diagnose > "$TMP/busy.out" 2>&1 || rc=$?
    [[ $rc == 75 ]] || fail "concurrent diagnostic returned $rc"
    assert_file_contains "$TMP/busy.out" 'Could not acquire the diagnostic report lock'
) 9> "$state/reports/.diagnose.lock"
[[ $(find "$state/reports" -maxdepth 1 -name 'phase0-*.json' | wc -l) -eq 1 ]] || fail 'concurrent diagnostic wrote another report'
pass 'diagnose refuses concurrent report recovery and publication'

# Generation failure keeps the previous complete report untouched.
cp "$report" "$TMP/previous.json"
# Inject failure at publication, after validation and temporary report creation.
cat > "$TMP/bin/mv" <<'EOF'
#!/bin/bash
[[ ${!#} == */phase0-*.json ]] && exit 74
exec "$REAL_MV" "$@"
EOF
chmod +x "$TMP/bin/mv"
if REAL_MV=$(command -v mv) run_diagnose > "$TMP/fail.out" 2>&1; then
    fail 'expected report-generation failure'
fi
assert_file_contains "$TMP/fail.out" 'Report generation failed'
rm -- "$TMP/bin/mv"
cmp -s "$report" "$TMP/previous.json" || fail 'previous complete report changed'
pass 'failed generation preserves previous report'

# Build detection is authoritative and tolerates a missing compiler.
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

# The detector function must run commands as argument arrays, never via eval.
if grep -Eq '\beval([[:space:]]|$)' "$ROOT/src/diagnose.sh"; then
    fail 'diagnose.sh still contains eval'
fi
pass 'diagnose.sh has no eval'

printf 'All report tests passed.\n'
