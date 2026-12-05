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
cat > "$FAKE/timeout" <<'EOF'
#!/usr/bin/env bash
shift
exec "$@"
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

cat > "$FAKE/lpstat-fail" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$FAKE/lpstat-fail"

PATH="$FAKE:$PATH" \
ONECLOUD_CUPS_PORT_PROBE="$FAKE/port-probe" \
CUPS_QUEUE=Office \
bash "$ROOT/src/network/ipp-status.sh" > "$TMP/ipp.out"
assert_contains "$TMP/ipp.out" 'CUPS_PORT_STATUS=DETECTED'
assert_contains "$TMP/ipp.out" 'IPP_REACHABILITY=DETECTED'
assert_contains "$TMP/ipp.out" 'QUEUE_EXISTS=DETECTED'
assert_contains "$TMP/ipp.out" 'CLIENT_PRINT=NOT_TESTED'
assert_not_contains "$TMP/ipp.out" 'CLIENT_PRINT=PASS'

temp_lpstat="$FAKE/lpstat"
cp "$temp_lpstat" "$FAKE/lpstat-ok"
cp "$FAKE/lpstat-fail" "$temp_lpstat"
set +e
PATH="$FAKE:$PATH" \
ONECLOUD_CUPS_PORT_PROBE="$FAKE/port-probe" \
CUPS_QUEUE=Office \
bash "$ROOT/src/network/ipp-status.sh" > "$TMP/ipp-fail.out"
ipp_fail_rc=$?
set -e
cp "$FAKE/lpstat-ok" "$temp_lpstat"
[[ "$ipp_fail_rc" -eq 1 ]] || fail 'IPP failure did not exit 1'
assert_contains "$TMP/ipp-fail.out" 'IPP_REACHABILITY=FAIL'
assert_contains "$TMP/ipp-fail.out" 'CLIENT_PRINT=NOT_TESTED'

PATH="$FAKE:$PATH" \
AVAHI_SERVICE_NAME='OneCloud Printer' \
bash "$ROOT/src/network/avahi-status.sh" > "$TMP/avahi.out"
assert_contains "$TMP/avahi.out" 'SERVICE_PUBLICATION=DETECTED'
assert_contains "$TMP/avahi.out" 'CLIENT_DISCOVERY=NOT_TESTED'
assert_contains "$TMP/avahi.out" 'CLIENT_PRINT=NOT_TESTED'

PATH="$FAKE:$PATH" bash "$ROOT/src/network/client-acceptance.sh" > "$TMP/client.out"
assert_contains "$TMP/client.out" 'WINDOWS_PRINT'
assert_contains "$TMP/client.out" 'ANDROID_MOPRIA_PRINT'
assert_contains "$TMP/client.out" 'IOS_MACOS_AIRPRINT_PRINT'
assert_contains "$TMP/client.out" 'LINUX_PRINT'
[[ ! -e "$TMP/lp-called" ]] || fail 'client-acceptance.sh invoked lp'

if PATH="$FAKE:$PATH" bash "$ROOT/src/network/client-acceptance.sh" --execute-print \
    > "$TMP/refuse.out" 2>&1; then
    fail 'client-acceptance.sh did not refuse execute mode'
fi
assert_contains "$TMP/refuse.out" 'REFUSED'

printf 'PASS: Phase 3 offline network-printing checks\n'
