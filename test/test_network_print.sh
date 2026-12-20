#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

assert_contains() {
    grep -Fq -- "$2" "$1" || fail "expected '$2' in $1"
}

assert_not_contains() {
    if grep -Fq -- "$2" "$1"; then
        fail "did not expect '$2' in $1"
    fi
}

expect_exit() {
    local expected=$1 output=$2 rc=0
    shift 2
    "$@" > "$output" 2>&1 || rc=$?
    if [[ "$rc" -ne "$expected" ]]; then
        cat "$output" >&2
        fail "expected exit $expected, got $rc for $*"
    fi
}

for script in \
    src/network/ipp-status.sh \
    src/network/avahi-status.sh \
    src/network/client-acceptance.sh \
    test/test_network_print.sh; do
    bash -n "$ROOT/$script" || fail "syntax error in $script"
done

if command -v python3 >/dev/null 2>&1; then
    python3 - "$ROOT/config/avahi/onecloud-printer.service.xml" <<'PY'
import sys
import xml.etree.ElementTree as ET
ET.parse(sys.argv[1])
PY
else
    printf 'NOT_TESTED: XML parser unavailable\n'
fi

for template in \
    config/avahi/onecloud-printer.service.xml \
    config/cups/onecloud-printer.conf; do
    if grep -Eiq '(^|[^0-9])(10\.[0-9]{1,3}|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' "$ROOT/$template"; then
        fail "private LAN address found in $template"
    fi
    if grep -Eiq '(password|passwd|secret|api[_-]?key|private[_-]?key)[[:space:]]*[:=]' "$ROOT/$template"; then
        fail "credential-like value found in $template"
    fi
    grep -Fq '__' "$ROOT/$template" || fail "template has no placeholders: $template"
done

assert_contains "$ROOT/config/avahi/onecloud-printer.service.xml" 'TEMPLATE ONLY'
assert_contains "$ROOT/config/avahi/onecloud-printer.service.xml" '_ipp._tcp'
assert_contains "$ROOT/config/avahi/onecloud-printer.service.xml" '__CUPS_QUEUE__'
assert_contains "$ROOT/config/avahi/onecloud-printer.service.xml" 'PPD'
assert_contains "$ROOT/docs/network-printing.md" 'CUPS can print locally without Avahi'
assert_contains "$ROOT/docs/network-printing.md" 'AirPrint'
assert_contains "$ROOT/docs/network-printing.md" 'Mopria'
assert_contains "$ROOT/docs/network-printing.md" 'CLIENT_PRINT'
assert_contains "$ROOT/docs/network-printing.md" 'NOT_TESTED'

FAKE="$TMP/bin"
mkdir -p "$FAKE"
cat > "$FAKE/lpstat" <<'EOF'
#!/usr/bin/env bash
[[ ${LPSTAT_FAIL:-0} == 0 ]] || exit 1
if [[ "${1:-}" == "-h" && "${3:-}" == "-r" ]]; then
    printf 'scheduler is running\n'
    exit 0
fi
if [[ "${1:-}" == "-h" && "${3:-}" == "-p" && "${4:-}" == "Office" ]]; then
    printf 'printer Office is idle\n'
    exit 0
fi
exit 1
EOF
cat > "$FAKE/port-probe" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$FAKE/avahi-browse" <<'EOF'
#!/usr/bin/env bash
printf '=;eth0;IPv4;OneCloud Printer;_ipp._tcp;local\n'
EOF
cat > "$FAKE/lp" <<EOF
#!/usr/bin/env bash
printf 'unexpected print command\n' > "$TMP/lp-called"
exit 99
EOF
chmod +x "$FAKE"/*

export PATH="$FAKE:$PATH"
export OCP_ROOT="$TMP/root" OCP_CONFIG_FILE='' ONECLOUD_CONFIG='' ONECLOUD_CONFIG_FILE=''
export CUPS_HOST=127.0.0.1 CUPS_PORT=631 CUPS_QUEUE=Office CUPS_PROBE_TIMEOUT=2
export ONECLOUD_CUPS_PORT_PROBE="$FAKE/port-probe"
export AVAHI_SERVICE_NAME='OneCloud Printer' AVAHI_SERVICE_TYPE=_ipp._tcp AVAHI_BROWSE_TIMEOUT=3

ipp="$ROOT/src/network/ipp-status.sh"
avahi="$ROOT/src/network/avahi-status.sh"
padded_port=00000000000000000000000065535
padded_timeout=00000000000000000000000060
bash -e "$ipp" --port "$padded_port" --timeout "$padded_timeout" > "$TMP/ipp.out"
assert_contains "$TMP/ipp.out" "CUPS_PORT=$padded_port"
assert_contains "$TMP/ipp.out" 'CUPS_PORT_STATUS=DETECTED'
assert_contains "$TMP/ipp.out" 'IPP_REACHABILITY=DETECTED'
assert_contains "$TMP/ipp.out" 'QUEUE_EXISTS=DETECTED'
assert_contains "$TMP/ipp.out" 'CLIENT_PRINT=NOT_TESTED'
assert_not_contains "$TMP/ipp.out" 'CLIENT_PRINT=PASS'

expect_exit 1 "$TMP/queue-fail.out" bash -e "$ipp" --queue Missing
assert_contains "$TMP/queue-fail.out" 'IPP_REACHABILITY=DETECTED'
assert_contains "$TMP/queue-fail.out" 'QUEUE_EXISTS=FAIL'
assert_contains "$TMP/queue-fail.out" 'CLIENT_PRINT=NOT_TESTED'
LPSTAT_FAIL=1 expect_exit 1 "$TMP/ipp-fail.out" bash -e "$ipp"
assert_contains "$TMP/ipp-fail.out" 'IPP_REACHABILITY=FAIL'
assert_contains "$TMP/ipp-fail.out" 'QUEUE_EXISTS=FAIL'
assert_contains "$TMP/ipp-fail.out" 'CLIENT_PRINT=NOT_TESTED'

bash -e "$avahi" --timeout "$padded_timeout" > "$TMP/avahi.out"
assert_contains "$TMP/avahi.out" 'SERVICE_PUBLICATION=DETECTED'
assert_contains "$TMP/avahi.out" 'CLIENT_DISCOVERY=NOT_TESTED'
assert_contains "$TMP/avahi.out" 'CLIENT_PRINT=NOT_TESTED'

# This decimal wraps to 1 in Bash arithmetic on a 64-bit system.
overflow=18446744073709551617
for port in 0 65536 "$overflow"; do
    expect_exit 64 "$TMP/bad-port.out" bash -e "$ipp" --port "$port"
    assert_contains "$TMP/bad-port.out" 'CUPS port out of range'
done
for seconds in 0 61 "$overflow"; do
    expect_exit 64 "$TMP/bad-ipp-timeout.out" bash -e "$ipp" --timeout "$seconds"
    assert_contains "$TMP/bad-ipp-timeout.out" 'Probe timeout must be between 1 and 60 seconds'
    expect_exit 64 "$TMP/bad-avahi-timeout.out" bash -e "$avahi" --timeout "$seconds"
    assert_contains "$TMP/bad-avahi-timeout.out" 'Browse timeout must be between 1 and 60 seconds'
done

NO_TIMEOUT="$TMP/no-timeout"
mkdir -p "$NO_TIMEOUT"
for cmd in bash cat dirname env grep python3; do
    ln -s "$(command -v "$cmd")" "$NO_TIMEOUT/$cmd"
done
export PROBE_CALLS="$TMP/probe-calls"
cat > "$NO_TIMEOUT/port-probe" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${0##*/}" >> "$PROBE_CALLS"
exit 1
EOF
chmod +x "$NO_TIMEOUT/port-probe"
for probe in lpstat avahi-browse; do
    ln -s port-probe "$NO_TIMEOUT/$probe"
done
PATH="$NO_TIMEOUT" ONECLOUD_CUPS_PORT_PROBE="$NO_TIMEOUT/port-probe" \
    expect_exit 2 "$TMP/ipp-no-timeout.out" bash -e "$ipp"
assert_contains "$TMP/ipp-no-timeout.out" 'CUPS_PORT_STATUS=NOT_TESTED'
assert_contains "$TMP/ipp-no-timeout.out" 'IPP_REACHABILITY=NOT_TESTED'
assert_contains "$TMP/ipp-no-timeout.out" 'QUEUE_EXISTS=NOT_TESTED'
PATH="$NO_TIMEOUT" expect_exit 2 "$TMP/avahi-no-timeout.out" bash -e "$avahi"
assert_contains "$TMP/avahi-no-timeout.out" 'SERVICE_PUBLICATION=NOT_TESTED'
[[ ! -e "$PROBE_CALLS" ]] || fail 'probe invoked without timeout'

cat > "$TMP/hanging-probe" <<'EOF'
#!/usr/bin/env bash
trap '' TERM
exec sleep 30
EOF
for probe in port-probe lpstat avahi-browse; do
    cp "$TMP/hanging-probe" "$FAKE/$probe"
done
expect_exit 1 "$TMP/ipp-hang.out" timeout --kill-after=1s 10s bash -e "$ipp" --timeout 1
assert_contains "$TMP/ipp-hang.out" 'CUPS_PORT_STATUS=FAIL'
assert_contains "$TMP/ipp-hang.out" 'IPP_REACHABILITY=FAIL'
assert_contains "$TMP/ipp-hang.out" 'QUEUE_EXISTS=FAIL'
assert_contains "$TMP/ipp-hang.out" 'CLIENT_PRINT=NOT_TESTED'
expect_exit 1 "$TMP/avahi-hang.out" timeout --kill-after=1s 5s bash -e "$avahi" --timeout 1
assert_contains "$TMP/avahi-hang.out" 'SERVICE_PUBLICATION=FAIL'
assert_contains "$TMP/avahi-hang.out" 'CLIENT_DISCOVERY=NOT_TESTED'
assert_contains "$TMP/avahi-hang.out" 'CLIENT_PRINT=NOT_TESTED'

bash "$ROOT/src/network/client-acceptance.sh" > "$TMP/client.out"
assert_contains "$TMP/client.out" 'WINDOWS_PRINT'
assert_contains "$TMP/client.out" 'ANDROID_MOPRIA_PRINT'
assert_contains "$TMP/client.out" 'IOS_MACOS_AIRPRINT_PRINT'
assert_contains "$TMP/client.out" 'LINUX_PRINT'
[[ ! -e "$TMP/lp-called" ]] || fail 'client-acceptance.sh invoked lp'

if bash "$ROOT/src/network/client-acceptance.sh" --execute-print \
    > "$TMP/refuse.out" 2>&1; then
    fail 'client-acceptance.sh did not refuse execute mode'
fi
assert_contains "$TMP/refuse.out" 'REFUSED'

mobile="$ROOT/src/network/mobile-print-status.sh"
cat > "$FAKE/ipptool" <<'EOF'
#!/usr/bin/env bash
[[ ${*: -2:1} == ipp://192.0.2.10:631/printers/Office && -r ${!#} ]] || exit 98
exit "${MOBILE_IPP_RC:-0}"
EOF
cat > "$FAKE/avahi-browse" <<'EOF'
#!/usr/bin/env bash
host=192.0.2.10 port=631 queue=Office urf='V1.4,W8,RS600' mopria=1.3
pdl=application/pdf,image/urf,image/pwg-raster
case ${MOBILE_FIXTURE:-good} in
    other-host) host=192.0.2.11 ;;
    other-port) port=8631 ;;
    other-queue) queue=Office2 ;;
    no-urf) urf='' ;;
    no-mopria) mopria='' ;;
    no-urf-pdl) pdl=application/pdf,image/pwg-raster ;;
    no-pwg-pdl) pdl=application/pdf,image/urf ;;
    no-airprint) [[ $2 != _universal._sub._ipp._tcp ]] || exit 0 ;;
esac
printf '=;eth0;IPv4;Mobile Queue;%s;local;print.local;%s;%s;"rp=printers/%s" "pdl=%s" "URF=%s" "mopria-certified=%s"\n' \
    "$2" "$host" "$port" "$queue" "$pdl" "$urf" "$mopria"
EOF
chmod +x "$FAKE/ipptool" "$FAKE/avahi-browse"
expect_exit 0 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
for status in MOBILE_IPP AIRPRINT_DNS_SD MOPRIA_DNS_SD; do
    assert_contains "$TMP/mobile.out" "$status=DETECTED"
done
for item in AIRPRINT_CLIENT_DISCOVERY AIRPRINT_PRINT MOPRIA_CLIENT_DISCOVERY MOPRIA_PRINT; do
    assert_contains "$TMP/mobile.out" "$item=NOT_TESTED"
done
for mode in other-host other-port other-queue; do
    MOBILE_FIXTURE=$mode expect_exit 1 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
    assert_contains "$TMP/mobile.out" 'AIRPRINT_DNS_SD=FAIL'
    assert_contains "$TMP/mobile.out" 'MOPRIA_DNS_SD=FAIL'
done
for mode in no-airprint no-urf no-urf-pdl; do
    MOBILE_FIXTURE=$mode expect_exit 1 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
    assert_contains "$TMP/mobile.out" 'AIRPRINT_DNS_SD=FAIL'
    assert_contains "$TMP/mobile.out" 'MOPRIA_DNS_SD=DETECTED'
done
for mode in no-mopria no-pwg-pdl; do
    MOBILE_FIXTURE=$mode expect_exit 1 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
    assert_contains "$TMP/mobile.out" 'MOPRIA_DNS_SD=FAIL'
    assert_contains "$TMP/mobile.out" 'AIRPRINT_DNS_SD=DETECTED'
done
MOBILE_IPP_RC=1 expect_exit 1 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
assert_contains "$TMP/mobile.out" 'MOBILE_IPP=FAIL'
PATH="$NO_TIMEOUT" expect_exit 2 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 Office
assert_contains "$TMP/mobile.out" 'MOBILE_IPP=NOT_TESTED'
assert_contains "$TMP/mobile.out" 'AIRPRINT_DNS_SD=NOT_TESTED'
assert_contains "$TMP/mobile.out" 'MOPRIA_DNS_SD=NOT_TESTED'
expect_exit 64 "$TMP/mobile.out" bash "$mobile" 192.0.2.256 Office
expect_exit 64 "$TMP/mobile.out" bash "$mobile" 192.0.2.10 ../Office

printf 'PASS: Phase 3 offline network-printing checks\n'
