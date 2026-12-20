#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d /tmp/onecloud-services.XXXXXX)
trap 'rm -rf -- "$TMP"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

installed_root="$TMP/root"
config="$installed_root/etc/onecloud-printer/onecloud-printer.conf"
state="$installed_root/var/lib/onecloud-printer"
services="$installed_root/usr/local/lib/onecloud-printer"
sysfs="$TMP/sys/bus/usb/devices"
usb_device="$TMP/sys/devices/platform/usb1/1-2"
mkdir -p "$TMP/bin" "$sysfs" "$usb_device"
printf '04e8\n' > "$usb_device/idVendor"
printf '3419\n' > "$usb_device/idProduct"

# Give the installed scripts core tools and simulated probes only.
for cmd in awk bash basename cat chmod cp cut date df dirname flock grep head install ln mkdir mktemp mv paste python3 readlink rm rmdir sha256sum sh sleep sort stat sync timeout tr uname wc; do
    ln -s "$(command -v "$cmd")" "$TMP/bin/$cmd"
done
cat > "$TMP/bin/probe" <<'EOF'
#!/bin/bash
reject() {
    printf '%s %s\n' "${0##*/}" "$*" >> "$TEST_TMP/forbidden"
    exit 97
}

case "${0##*/}:$#:$*" in
    'systemctl:3:is-active --quiet cups')
        [[ ! -e $TEST_TMP/cups-inactive ]] || exit 3
        printf 'cups-ready\n' >> "$TEST_TMP/probes"
        exit 0 ;;
    'systemctl:2:is-active cups'|'systemctl:2:is-active saned')
        printf 'active\n'
        exit 0 ;;
    'systemctl:2:is-active avahi-daemon'|'systemctl:2:is-active airsaned'|'systemctl:2:is-active saned.socket')
        printf 'inactive\n'
        exit 3 ;;
    'scanimage:1:-L')
        printf 'sane-listed\n' >> "$TEST_TMP/probes"
        printf 'device `xerox_mfp:libusb:001:002\x27 is a Samsung SCX-4521F\n'
        [[ ! -e $TEST_TMP/sane-failed ]] || exit 1
        exit 0 ;;
    find:*)
        for arg; do
            case "$arg" in /sys/bus/usb*|/sys/devices*) reject "$@" ;; esac
        done
        exec "$REAL_FIND" "$@" ;;
esac
reject "$@"
EOF
chmod +x "$TMP/bin/probe"
for cmd in find systemctl scanimage lp lpr lpadmin lpstat cancel scanadf sane-find-scanner lsusb udevadm; do
    ln -s probe "$TMP/bin/$cmd"
done

# Runtime paths and retry bounds also keep all state inside the simulated installation.
runner=(env -i "PATH=$TMP/bin" LC_ALL=C "TMPDIR=$TMP" "TEST_TMP=$TMP"
    "REAL_FIND=$(command -v find)" "OCP_ROOT=$installed_root" OCP_SKIP_SYSTEMD=1
    "OCP_USB_SYSFS_ROOT=$sysfs"
    USB_WAIT_TIMEOUT=1 RETRY_MAX_ATTEMPTS=1)
"${runner[@]}" bash "$ROOT/install/install.sh"
cat > "$config" <<'EOF'
AUTO_PRINT_TEST=0
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
SOFTWARE_VERSION=services-fixture
EOF

run_service() {
    local name=$1 expected_exit=$2 rc=0
    "${runner[@]}" bash "$services/service-$name.sh" > "$TMP/$name.out" 2>&1 || rc=$?
    if [[ -s $TMP/forbidden ]]; then
        cat "$TMP/forbidden" >&2
        fail "$name attempted hardware I/O or accessed host USB sysfs"
    fi
    if (( rc != expected_exit )); then
        cat "$TMP/$name.out" >&2
        fail "$name exited $rc, expected $expected_exit"
    fi
}

assert_component() {
    python3 - "$state/status.d/$1.json" "$1" "$2" <<'PY'
import json
import sys

path, component, expected = sys.argv[1:]
with open(path, encoding="utf-8") as file:
    status = json.load(file)
assert status["component"] == component, status
assert status["status"] == expected, status
assert status["software_version"] == "services-fixture", status
PY
}

assert_diagnose() {
    local report
    report=$(sed -n 's/^REPORT=//p' "$TMP/diagnose.out")
    [[ $report == "$state/reports/"*.json ]] || fail "unexpected diagnostic report path: $report"
    python3 - "$report" "$state/status.json" "$1" <<'PY'
import json
import sys

report_path, status_path, expected_usb = sys.argv[1:]
with open(report_path, encoding="utf-8") as file:
    report = json.load(file)
with open(status_path, encoding="utf-8") as file:
    status = json.load(file)
assert report["complete"] is True, report
assert report["software_version"] == status["software_version"] == "services-fixture", status
assert report["report_id"] == status["report_id"], status
assert report["printer_usb_status"] == status["printer_usb_status"] == expected_usb, status
assert report["safety"] == {"AUTO_PRINT_TEST": 0, "AUTO_SCAN_TEST": 0, "AUTO_ADF_TEST": 0}, report["safety"]
items = {item["id"]: item["status"] for item in report["items"]}
assert items.get("usb_printer") == ("FAIL" if expected_usb == "PENDING" else expected_usb), items
for probe in ("cups_installed", "cups_active", "sane_installed", "saned_active"):
    assert items.get(probe) == "DETECTED", items
PY
}

printer_status="$state/status.d/printer.json"
scan_status="$state/status.d/scan.json"
diagnose_status="$state/status.json"

run_service printer 1
[[ ! -e $scan_status && ! -e $diagnose_status ]] || fail 'printer created another service status'
cp "$printer_status" "$TMP/printer.before"
run_service scan 1
cmp -s "$printer_status" "$TMP/printer.before" || fail 'scan overwrote printer status'
[[ ! -e $diagnose_status ]] || fail 'scan created diagnose status'
[[ ! -e $TMP/probes ]] || fail 'printer or scan ran a probe without USB'
cp "$scan_status" "$TMP/scan.before"
run_service diagnose 0
cmp -s "$printer_status" "$TMP/printer.before" || fail 'diagnose overwrote printer status'
cmp -s "$scan_status" "$TMP/scan.before" || fail 'diagnose overwrote scan status'
assert_component printer FAIL
assert_component scan FAIL
assert_diagnose PENDING
printf 'ok - missing USB fails printer and scan independently\n'

# /sys/bus/usb/devices contains relative links into /sys/devices on Linux.
ln -s ../../../devices/platform/usb1/1-2 "$sysfs/1-2"
cp "$diagnose_status" "$TMP/diagnose.before"
run_service printer 0
cmp -s "$scan_status" "$TMP/scan.before" || fail 'printer overwrote scan status'
cmp -s "$diagnose_status" "$TMP/diagnose.before" || fail 'printer overwrote diagnose status'
assert_component printer DETECTED
cp "$printer_status" "$TMP/printer.before"
run_service scan 0
cmp -s "$printer_status" "$TMP/printer.before" || fail 'scan overwrote printer status'
cmp -s "$diagnose_status" "$TMP/diagnose.before" || fail 'scan overwrote diagnose status'
assert_component scan DETECTED
printf 'cups-ready\nsane-listed\n' > "$TMP/expected-probes"
cmp -s "$TMP/expected-probes" "$TMP/probes" || fail 'expected CUPS readiness and SANE list probes'
cp "$scan_status" "$TMP/scan.before"
run_service diagnose 0
cmp -s "$printer_status" "$TMP/printer.before" || fail 'diagnose overwrote printer status'
cmp -s "$scan_status" "$TMP/scan.before" || fail 'diagnose overwrote scan status'
assert_diagnose DETECTED
printf 'ok - linked USB and read-only CUPS/SANE probes report DETECTED\n'

rm -- "$TMP/bin/timeout"
cp "$TMP/probes" "$TMP/probes.before"
run_service printer 69
assert_component printer FAIL
cmp -s "$TMP/probes" "$TMP/probes.before" || fail 'printer probed without timeout'
grep -Fq 'timeout or systemctl is unavailable' "$printer_status" || fail 'missing dependency confused with CUPS failure'
ln -s "$(command -v timeout)" "$TMP/bin/timeout"
printf 'ok - missing timeout prevents CUPS probe and records a dependency failure\n'

touch "$TMP/cups-inactive" "$TMP/sane-failed"
run_service printer 1
run_service scan 1
assert_component printer FAIL
assert_component scan FAIL
grep -Fq 'printer FAIL:' "$installed_root/var/log/onecloud-printer/printer.log" || fail 'printer failure log missing'
grep -Fq 'scan FAIL:' "$installed_root/var/log/onecloud-printer/scan.log" || fail 'scanner failure log missing'
printf 'ok - inactive CUPS and failed SANE enumeration persist separate failures\n'

printf 'UNKNOWN_KEY=1\n' >> "$config"
run_service printer 78
run_service scan 78
python3 - "$printer_status" "$scan_status" <<'PY'
import json, sys
for path in sys.argv[1:]:
    with open(path, encoding='utf-8') as file:
        status = json.load(file)
    assert status['status'] == 'FAIL', status
    assert 'configuration rejected' in status['detail'], status
PY
printf 'ok - invalid configuration records failure in both installed readiness services\n'

# The AirSane reference unit is not deployed by this test; guard its LAN contract.
python3 - "$ROOT/config/airsaned.service" <<'PY'
import configparser
import shlex
import sys

config = configparser.ConfigParser(interpolation=None)
with open(sys.argv[1], encoding="utf-8") as unit:
    # systemd permits repeated Environment= assignments. Keep strict parsing for the guarded directives.
    config.read_string("".join(line for line in unit if not line.lstrip().startswith("Environment=")))
service = config["Service"]
assert service["User"] == service["Group"] == "saned"
assert service["ExecStartPre"] == "/usr/bin/test -s /etc/airsane/onecloud/access.conf"
flags = shlex.split(service["ExecStart"])[1:]
for key, value in {
    "interface": "eth0",
    "web-interface": "false",
    "access-file": "/etc/airsane/onecloud/access.conf",
    "local-scanners-only": "true",
}.items():
    assert [flag for flag in flags if flag == f"--{key}" or flag.startswith(f"--{key}=")] == [f"--{key}={value}"]
PY
printf 'ok - AirSane reference unit retains LAN and allowlist safeguards\n'
