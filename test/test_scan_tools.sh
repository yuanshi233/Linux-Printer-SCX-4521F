#!/usr/bin/env bash
set -euo pipefail
ROOT=${ROOT_DIR:-$(pwd)}
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_contains() { grep -Fq -- "$2" "$1" || fail "missing '$2' in $1"; }
assert_not_contains() { ! grep -Fq -- "$2" "$1" || fail "unexpected '$2' in $1"; }

for script in src/scan/usb-detect.sh src/scan/sane-detect.sh src/scan/scan-flat.sh src/scan/scan-adf.sh src/scan/pdf-merge.sh src/scan/airsane-status.sh; do
    bash -n "$ROOT/$script" || fail "syntax: $script"
done
pass 'shell syntax'

mkdir -p "$TMP/usb/1-1" "$TMP/bin"
printf '04e8\n' > "$TMP/usb/1-1/idVendor"
printf '3419\n' > "$TMP/usb/1-1/idProduct"
USB_SYSFS_ROOT="$TMP/usb" bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb.out" || fail "USB fixture"
assert_contains "$TMP/usb.out" "USB_DETECTION=DETECTED"
assert_contains "$TMP/usb.out" "SANE_ENUMERATION=NOT_TESTED"
assert_contains "$TMP/usb.out" "SCAN_FLAT=NOT_TESTED"
assert_contains "$TMP/usb.out" "SCAN_ADF=NOT_TESTED"
pass 'USB detection does not imply scan success'

printf 'none\n' > "$TMP/empty-usb"
mkdir -p "$TMP/empty"
USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb-none.out" 2>&1 || true
assert_contains "$TMP/usb-none.out" "USB_DETECTION=NOT_TESTED"
pass 'USB non-detection'

cat > "$TMP/bin/lsusb" <<'EOF'
#!/usr/bin/env bash
printf 'Bus 001 Device 002: ID 04e8:3419 Samsung SCX-4521F
'
EOF
cat > "$TMP/bin/sane-find-scanner" <<'EOF'
#!/usr/bin/env bash
printf 'found USB scanner (vendor=0x04e8, product=0x3419)
'
EOF
cat > "$TMP/bin/scanimage" <<'EOF'
#!/usr/bin/env bash
printf 'device xerox_mfp:libusb:001:002 is a Samsung SCX-4521 series
'
EOF
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TMP/bin/avahi-browse" <<'EOF'
#!/usr/bin/env bash
printf '=;eth0;IPv4;AirSane;_uscan._tcp;local
'
EOF
chmod +x "$TMP/bin"/*
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" bash "$ROOT/src/scan/sane-detect.sh" > "$TMP/sane.out" || fail "sane layers fixture"
assert_contains "$TMP/sane.out" "USB_DETECTION=DETECTED"
assert_contains "$TMP/sane.out" "SANE_FIND_SCANNER=DETECTED"
assert_contains "$TMP/sane.out" "SANE_ENUMERATION=DETECTED"
assert_contains "$TMP/sane.out" "SCAN_FLAT=NOT_TESTED"
assert_contains "$TMP/sane.out" "SCAN_ADF=NOT_TESTED"
pass 'four scan levels remain independent'

PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/none" AUTO_SCAN_TEST=1 bash "$ROOT/src/scan/scan-flat.sh" > "$TMP/flat-no-confirm.out" || true
assert_contains "$TMP/flat-no-confirm.out" "STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/none" AUTO_SCAN_TEST=0 bash "$ROOT/src/scan/scan-flat.sh" --confirm > "$TMP/flat-disabled.out" || true
assert_contains "$TMP/flat-disabled.out" "STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/none" AUTO_ADF_TEST=1 bash "$ROOT/src/scan/scan-adf.sh" > "$TMP/adf-no-confirm.out" || true
assert_contains "$TMP/adf-no-confirm.out" "STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/none" AUTO_ADF_TEST=0 bash "$ROOT/src/scan/scan-adf.sh" --confirm > "$TMP/adf-disabled.out" || true
assert_contains "$TMP/adf-disabled.out" "STATUS=SKIPPED"
pass 'scan and ADF guard refusals'

printf 'not a pdf\n' > "$TMP/a.pdf"
printf 'not a pdf\n' > "$TMP/b.pdf"
if PATH="$TMP/no-pdfunite:$PATH" bash "$ROOT/src/scan/pdf-merge.sh" "$TMP/out.pdf" "$TMP/a.pdf" "$TMP/b.pdf" > "$TMP/pdf-missing.out" 2>&1; then
    fail 'pdf merge without pdfunite succeeded'
fi
assert_contains "$TMP/pdf-missing.out" "STATUS=NOT_TESTED"
test ! -e "$TMP/out.pdf" || fail 'pdf output created without pdfunite'
cat > "$TMP/bin/pdfunite" <<'EOF'
#!/usr/bin/env bash
for last; do :; done
printf 'fake merged pdf\n' > "$last"
EOF
chmod +x "$TMP/bin/pdfunite"
PATH="$TMP/bin:$PATH" bash "$ROOT/src/scan/pdf-merge.sh" "$TMP/out.pdf" "$TMP/a.pdf" "$TMP/b.pdf" > "$TMP/pdf.out"
assert_contains "$TMP/pdf.out" "STATUS=PASS"
assert_contains "$TMP/out.pdf" "fake merged pdf"
pass 'PDF merge fallback and explicit inputs'

PATH="$TMP/bin:$PATH" AIRSANE_SERVICE_NAME=AirSane bash "$ROOT/src/scan/airsane-status.sh" > "$TMP/airsane.out" || true
assert_contains "$TMP/airsane.out" "CLIENT_DISCOVERY=NOT_TESTED"
assert_contains "$TMP/airsane.out" "CLIENT_SCAN=NOT_TESTED"
assert_contains "$TMP/airsane.out" "MOPRIA_SCAN_COMPATIBILITY=PENDING"
assert_not_contains "$TMP/airsane.out" "CLIENT_SCAN=PASS"
pass 'AirSane status does not imply scan success'

python3 - "$ROOT/config/avahi/onecloud-scan.service.xml" <<'PY' || fail 'Avahi scan XML'
import sys
import xml.etree.ElementTree as ET
ET.parse(sys.argv[1])
PY
for template in "$ROOT/config/avahi/onecloud-scan.service.xml" "$ROOT/config/saned/saned.conf"; do
    if grep -Eiq '(^|[^0-9])(10\.[0-9]{1,3}|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' "$template"; then
        fail "private LAN address found in $template"
    fi
    grep -Fq '__' "$template" || fail "placeholders missing in $template"
done
pass 'scan config templates are placeholder-only'
printf 'All scan tool tests passed.\n'
