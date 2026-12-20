#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
export OCP_ROOT="$TMP/root"
unset OCP_USB_SYSFS_ROOT
cat > "$TMP/safe.conf" <<EOF
AUTO_PRINT_TEST=0
EOF

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_contains() { grep -Fq -- "$2" "$1" || fail "missing '$2' in $1"; }

for script in src/print/usb-detect.sh src/print/cups-status.sh src/print/cups-setup.sh src/print/print-test.sh; do
    bash -n "$ROOT/$script" || fail "syntax: $script"
done
pass 'shell syntax'

mkdir -p "$TMP/bin" "$TMP/usb/1-1" "$TMP/usb-target/1-2"
printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/bin/lsusb"
chmod +x "$TMP/bin/lsusb"
printf 'none\n' > "$TMP/empty"
printf '04E8\n' > "$TMP/usb-target/1-2/idVendor"
printf '3419\n' > "$TMP/usb-target/1-2/idProduct"
ln -s "$TMP/usb-target/1-2" "$TMP/usb/1-2"
PATH="$TMP/bin:$PATH" OCP_USB_SYSFS_ROOT="$TMP/usb" USB_SYSFS_ROOT="$TMP/usb-target" \
    USB_LSUSB_SNAPSHOT="$TMP/empty" bash "$ROOT/src/print/usb-detect.sh" > "$TMP/usb-symlink.out" || fail 'USB sysfs link was not detected'
grep -Fxq $'DEVICE\tvid=04e8\tpid=3419\tbus=usb\tport=1-2' "$TMP/usb-symlink.out" || fail 'USB sysfs record changed'
assert_contains "$TMP/usb-symlink.out" 'STATUS=DETECTED'
pass 'USB detection follows sysfs device links'
rm -- "$TMP/usb/1-2"
printf '0000\n' > "$TMP/usb/1-1/idVendor"
printf '0000\n' > "$TMP/usb/1-1/idProduct"
if PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty" \
    bash "$ROOT/src/print/usb-detect.sh" > "$TMP/usb.out" 2>&1; then
    fail 'USB non-detection returned success'
fi
assert_contains "$TMP/usb.out" 'STATUS=NOT_TESTED'
pass 'USB non-detection'

PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT='' \
    bash "$ROOT/src/print/usb-detect.sh" > "$TMP/usb2.out" 2>&1 || true
assert_contains "$TMP/usb2.out" 'STATUS=NOT_TESTED'
pass 'USB non-detection with empty lsusb'

printf 'Bus 001 Device 002: ID 04e8:3419 Samsung SCX-4521F\nBus 001 Device 003: ID 04e8:3419 Samsung SCX-4521F\n' > "$TMP/usb.snapshot"
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/usb.snapshot" \
    bash "$ROOT/src/print/usb-detect.sh" > "$TMP/usb-snapshot.out" || fail 'USB snapshot was not detected'
[[ $(grep -Fxc $'DEVICE\tvid=04e8\tpid=3419\tsource=lsusb' "$TMP/usb-snapshot.out") == 2 ]] || fail 'USB snapshot records changed'
assert_contains "$TMP/usb-snapshot.out" 'STATUS=DETECTED'
pass 'USB snapshot preserves one print record per matching device'

PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_PRINT_TEST=0 \
    bash "$ROOT/src/print/print-test.sh" --confirm > "$TMP/print0.out"
assert_contains "$TMP/print0.out" 'STATUS=SKIPPED'
pass 'AUTO_PRINT_TEST=0 refusal'

PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_PRINT_TEST=1 \
    bash "$ROOT/src/print/print-test.sh" > "$TMP/print1.out"
assert_contains "$TMP/print1.out" 'STATUS=SKIPPED'
pass 'missing confirmation refusal'

printf '#!/usr/bin/env bash\necho fake-cups\n' > "$TMP/bin/lpadmin"
printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/bin/lpstat"
chmod +x "$TMP/bin/lpadmin" "$TMP/bin/lpstat"
PATH="$TMP/bin:$PATH" bash "$ROOT/src/print/cups-setup.sh" > "$TMP/setup.out"
assert_contains "$TMP/setup.out" 'MODE=dry-run'
assert_contains "$TMP/setup.out" 'STATUS=NOT_TESTED'
pass 'dry-run setup'

# Apply must not create a queue without an explicit, valid USB device URI.
printf '*cupsFilter: "application/vnd.cups-raster 0 rastertoqpdl"\n' > "$TMP/test.ppd"
if PATH="$TMP/bin:$PATH" bash "$ROOT/src/print/cups-setup.sh" --apply --ppd "$TMP/test.ppd" > "$TMP/no-uri.out" 2>&1; then
    fail 'CUPS apply without a device URI succeeded'
fi
grep -Fq 'explicit USB device URI' "$TMP/no-uri.out" || fail 'missing no-URI refusal'
! grep -Fq 'file:///dev/null' "$ROOT/src/print/cups-setup.sh" || fail 'hardcoded null URI remains'
if PATH="$TMP/bin:$PATH" bash "$ROOT/src/print/cups-setup.sh" --apply --ppd "$TMP/test.ppd" --device-uri file:///dev/null > "$TMP/bad-uri.out" 2>&1; then
    fail 'CUPS apply accepted file URI'
fi
grep -Fq 'Only an explicit USB device URI' "$TMP/bad-uri.out" || fail 'missing URI scheme refusal'
pass 'CUPS apply requires explicit USB URI and rejects null URI'

cat > "$TMP/bin/lpadmin" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$TMP/lpadmin-calls"
exit "\${LPADMIN_STATUS:-0}"
EOF
chmod +x "$TMP/bin/lpadmin"
PATH="$TMP/bin:$PATH" bash "$ROOT/src/print/cups-setup.sh" --apply --ppd "$TMP/test.ppd" --device-uri usb://Samsung/SCX-4521F > "$TMP/apply.out"
grep -Fq -- '-v usb://Samsung/SCX-4521F' "$TMP/lpadmin-calls" || fail 'lpadmin did not receive explicit URI'
pass 'CUPS queue creation uses caller-supplied USB URI'

setup_rc=0
PATH="$TMP/bin:$PATH" LPADMIN_STATUS=42 bash "$ROOT/src/print/cups-setup.sh" --apply --ppd "$TMP/test.ppd" \
    --device-uri usb://Samsung/SCX-4521F > "$TMP/apply-fail.out" || setup_rc=$?
[[ $setup_rc == 42 ]] || fail "lpadmin failure returned $setup_rc, expected 42"
grep -Fxq 'STATUS=FAIL' "$TMP/apply-fail.out" || fail 'lpadmin failure is missing stdout STATUS=FAIL'
grep -Eq '^NOTE=.+$' "$TMP/apply-fail.out" || fail 'lpadmin failure is missing a stdout NOTE'
pass 'CUPS queue failure reports status and preserves the lpadmin exit code'

PATH="$TMP/bin:$PATH" bash "$ROOT/src/print/cups-status.sh" > "$TMP/cups.out"
assert_contains "$TMP/cups.out" 'CUPS_INSTALLED=DETECTED'
assert_contains "$TMP/cups.out" 'CUPS_RUNNING=FAIL'
assert_contains "$TMP/cups.out" 'CUPS_QUEUES=FAIL'
assert_contains "$TMP/cups.out" 'CLIENT_PRINT_SUCCESS=NOT_TESTED'
pass 'CUPS failure remains layered'

mkdir -p "$TMP/no-lpstat"
for cmd in bash grep; do ln -sf "$(command -v "$cmd")" "$TMP/no-lpstat/$cmd"; done
PATH="$TMP/no-lpstat" bash "$ROOT/src/print/cups-status.sh" > "$TMP/cups-missing.out"
assert_contains "$TMP/cups-missing.out" 'CUPS_QUEUES=NOT_TESTED'
pass 'missing lpstat is not a queue result'

printf 'All print tool tests passed.\n'