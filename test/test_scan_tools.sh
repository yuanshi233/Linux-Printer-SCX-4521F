#!/usr/bin/env bash
set -euo pipefail
ROOT=${ROOT_DIR:-$(pwd)}
TMP_ROOT=$(mktemp -d)
TMP="$TMP_ROOT/private"
mkdir -p "$TMP"
chmod 0700 "$TMP"
export ONECLOUD_TRUSTED_TEST_ROOT="$TMP"
export USB_SYSFS_ROOT="$TMP/empty-usb-root"
mkdir -p "$USB_SYSFS_ROOT"
export ONECLOUD_LOG_TO_FILE=0
trap 'rm -rf -- "$TMP_ROOT"' EXIT
cat > "$TMP/safe.conf" <<EOF
AUTO_SCAN_TEST=0
AUTO_ADF_TEST=0
EOF
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$*"; }
assert_contains() { grep -Fq -- "$2" "$1" || fail "missing '$2' in $1"; }
assert_not_contains() { ! grep -Fq -- "$2" "$1" || fail "unexpected '$2' in $1"; }

for script in src/scan/usb-detect.sh src/scan/sane-detect.sh src/scan/scan-flat.sh src/scan/scan-adf.sh src/scan/scan-common.sh src/scan/pdf-merge.sh src/scan/airsane-status.sh; do
    bash -n "$ROOT/$script" || fail "syntax: $script"
done
pass 'shell syntax'

mkdir -p "$TMP/usb/1-1" "$TMP/bin"
printf '04e8\n' > "$TMP/usb/1-1/idVendor"
printf '3419\n' > "$TMP/usb/1-1/idProduct"
printf 'none\n' > "$TMP/empty-usb"
USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb.out" || fail "USB fixture"
assert_contains "$TMP/usb.out" "USB_DETECTION=DETECTED"
assert_contains "$TMP/usb.out" "SANE_ENUMERATION=NOT_TESTED"
assert_contains "$TMP/usb.out" "SCAN_FLAT=NOT_TESTED"
assert_contains "$TMP/usb.out" "SCAN_ADF=NOT_TESTED"
pass 'USB detection does not imply scan success'

mkdir -p "$TMP/empty"
USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb-none.out" 2>&1 || true
assert_contains "$TMP/usb-none.out" "USB_DETECTION=NOT_TESTED"
pass 'USB non-detection'

cat > "$TMP/bin/lsusb" <<'EOF'
#!/usr/bin/env bash
printf 'Bus 001 Device 002: ID 04e8:3419 Samsung SCX-4521F\n'
EOF
cat > "$TMP/bin/sane-find-scanner" <<'EOF'
#!/usr/bin/env bash
printf 'found USB scanner (vendor=0x04e8, product=0x3419)\n'
EOF
cat > "$TMP/bin/scanimage" <<'EOF'
#!/usr/bin/env bash
printf 'device xerox_mfp:libusb:001:002 is a Samsung SCX-4521 series\n'
EOF
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$TMP/bin/avahi-browse" <<'EOF'
#!/usr/bin/env bash
printf '=;eth0;IPv4;AirSane;_uscan._tcp;local\n'
EOF
chmod +x "$TMP/bin"/*
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" bash "$ROOT/src/scan/sane-detect.sh" > "$TMP/sane.out" || fail "sane layers fixture"
assert_contains "$TMP/sane.out" "USB_DETECTION=DETECTED"
assert_contains "$TMP/sane.out" "SANE_FIND_SCANNER=DETECTED"
assert_contains "$TMP/sane.out" "SANE_ENUMERATION=DETECTED"
assert_contains "$TMP/sane.out" "SCAN_FLAT=NOT_TESTED"
assert_contains "$TMP/sane.out" "SCAN_ADF=NOT_TESTED"
pass 'four scan levels remain independent'
! grep -Eq '/tmp/onecloud-sane-find\.\$\$|onecloud-sane-find\.\$@' "$ROOT/src/scan/sane-detect.sh" || fail 'predictable SANE temp name remains'
pass 'SANE detection uses mktemp'

PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_SCAN_TEST=1 bash "$ROOT/src/scan/scan-flat.sh" > "$TMP/flat-no-confirm.out" || true
assert_contains "$TMP/flat-no-confirm.out" "STATUS=SKIPPED"
assert_contains "$TMP/flat-no-confirm.out" "FLATBED_STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_SCAN_TEST=0 bash "$ROOT/src/scan/scan-flat.sh" --confirm > "$TMP/flat-disabled.out" || true
assert_contains "$TMP/flat-disabled.out" "STATUS=SKIPPED"
assert_contains "$TMP/flat-disabled.out" "FLATBED_STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_ADF_TEST=1 bash "$ROOT/src/scan/scan-adf.sh" > "$TMP/adf-no-confirm.out" || true
assert_contains "$TMP/adf-no-confirm.out" "STATUS=SKIPPED"
assert_contains "$TMP/adf-no-confirm.out" "ADF_STATUS=SKIPPED"
PATH="$TMP/bin:$PATH" ONECLOUD_CONFIG="$TMP/safe.conf" AUTO_ADF_TEST=0 bash "$ROOT/src/scan/scan-adf.sh" --confirm > "$TMP/adf-disabled.out" || true
assert_contains "$TMP/adf-disabled.out" "STATUS=SKIPPED"
assert_contains "$TMP/adf-disabled.out" "ADF_STATUS=SKIPPED"
pass 'flatbed and ADF authorization are independent'

cat > "$TMP/scan.conf" <<EOF
AUTO_SCAN_TEST=1
AUTO_ADF_TEST=1
EOF
export ONECLOUD_CONFIG="$TMP/scan.conf"
export SCAN_TIMEOUT=10
export SCANIMAGE_CALLS="$TMP/scanimage-calls"
export SCANIMAGE_FIXTURES="$TMP"
export SCANIMAGE_MODE=good
export PATH="$TMP/bin:$PATH"

python3 - "$TMP" <<'PY'
from pathlib import Path
import struct
import sys
import zlib


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


out = Path(sys.argv[1])
signature = b"\x89PNG\r\n\x1a\n"
end = chunk(b"IEND", b"")
# A grayscale image whose two IDAT chunks expand across decoder buffers.
width, height = 257, 512
header = chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0))
pixels = zlib.compress((b"\x04" + bytes(width)) * height)
valid = signature + header + chunk(b"IDAT", pixels[:6]) + chunk(b"IDAT", pixels[6:]) + end
(out / "valid.png").write_bytes(valid)
(out / "markers-only.png").write_bytes(signature + end)
(out / "bad-crc.png").write_bytes(valid[:-13] + bytes([valid[-13] ^ 1]) + end)
(out / "short-idat.png").write_bytes(signature + header + chunk(b"IDAT", pixels[:-1]) + end)
(out / "short-image.png").write_bytes(signature + header + chunk(b"IDAT", zlib.compress(b"\x00abc")) + end)
PY

cat > "$TMP/bin/scanimage" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ $# == 1 && $1 == -L ]]; then
    printf 'device test:device is a simulated scanner\n'
    exit 0
fi
printf '%s\n' "$*" >> "$SCANIMAGE_CALLS"
[[ ${1:-} == -d && ${2:-} == test:device ]] || exit 9
shift 2
option=source
[[ $SCANIMAGE_MODE != alternate ]] || option=scan-source
source=''
query=0
format=''
output=''
batch=''
for arg; do
    case "$arg" in
        "--$option="*) source=${arg#*=} ;;
        --all-options) query=1 ;;
        --format=*) format=${arg#*=} ;;
        --output-file=*) output=${arg#*=} ;;
        --batch=*) batch=${arg#*=} ;;
        *) exit 9 ;;
    esac
done
if (( query )); then
    [[ -z $output && -z $batch ]] || exit 9
    if [[ -z $source ]]; then
        case "$SCANIMAGE_MODE" in
            no-flatbed) printf '    --source ADF|Flatbed Plus [ADF]\n        Flatbed is mentioned here.\n' ;;
            no-adf) printf '    --source Flatbed|ADF Duplex [Flatbed]\n' ;;
            inactive) printf '    --source Flatbed|ADF [inactive]\n' ;;
            discovery-timeout) exec sleep 15 ;;
            *) printf '    --%s Flatbed|ADF [Flatbed]\n' "$option" ;;
        esac
    else
        case "$SCANIMAGE_MODE" in
            rejected) exit 9 ;;
            reverted) printf '    --%s Flatbed|ADF [Flatbed]\n' "$option" ;;
            changed-option) printf '    --source Flatbed|ADF [Flatbed]\n    --scan-source Flatbed|ADF [ADF]\n' ;;
            probe-timeout) exec sleep 15 ;;
            *) printf '    --%s Flatbed|ADF [%s]\n' "$option" "$source" ;;
        esac
    fi
    exit 0
fi
[[ $format == png ]] || exit 9
case "$source" in
    Flatbed)
        [[ -n $output && -z $batch ]] || exit 9
        case "$SCANIMAGE_MODE" in
            empty-flat) : > "$output" ;;
            markers-only|bad-crc|short-idat|short-image) cp "$SCANIMAGE_FIXTURES/$SCANIMAGE_MODE.png" "$output" ;;
            *) cp "$SCANIMAGE_FIXTURES/valid.png" "$output" ;;
        esac
        ;;
    ADF)
        [[ -n $batch && -z $output ]] || exit 9
        [[ $SCANIMAGE_MODE != no-pages ]] || exit 0
        cp "$SCANIMAGE_FIXTURES/valid.png" "${batch//%04d/0001}"
        case "$SCANIMAGE_MODE" in
            one-page) exit 0 ;;
            bad-second-page) cp "$SCANIMAGE_FIXTURES/short-idat.png" "${batch//%04d/0002}" ;;
            scan-error) exit 9 ;;
            scan-timeout) trap '' TERM; exec sleep 15 ;;
            *) cp "$SCANIMAGE_FIXTURES/valid.png" "${batch//%04d/0002}" ;;
        esac
        ;;
    *) exit 9 ;;
esac
EOF
chmod +x "$TMP/bin/scanimage"

expect_failure() {
    local output=$1
    shift
    if "$@" > "$output" 2>&1; then
        fail "unexpected success in $output"
    fi
    assert_contains "$output" 'STATUS=FAIL'
}

flat="$ROOT/src/scan/scan-flat.sh"
adf="$ROOT/src/scan/scan-adf.sh"
: > "$SCANIMAGE_CALLS"
for script in "$flat" "$adf"; do
    expect_failure "$TMP/no-device.out" bash "$script" --confirm --device ''
    assert_contains "$TMP/no-device.out" 'SANE device must be supplied'
    for seconds in '' 000 99999999999999999999999999999; do
        SCAN_TIMEOUT=$seconds expect_failure "$TMP/invalid-timeout.out" bash "$script" --confirm --device test:device
        assert_contains "$TMP/invalid-timeout.out" 'SCAN_TIMEOUT must be'
    done
done
mkdir -p "$TMP/no-timeout"
for cmd in bash cat dirname grep id mkdir mktemp python3 readlink realpath rm stat; do
    ln -sf "$(command -v "$cmd")" "$TMP/no-timeout/$cmd"
done
ln -sf "$TMP/bin/scanimage" "$TMP/no-timeout/scanimage"
expect_failure "$TMP/no-timeout.out" env PATH="$TMP/no-timeout" bash "$flat" --confirm --device test:device
assert_contains "$TMP/no-timeout.out" 'timeout is required'
[[ ! -s $SCANIMAGE_CALLS ]] || fail 'scanner invoked before device/timeout guards'
pass 'both scans require an explicit device and a bounded timeout'

: > "$SCANIMAGE_CALLS"
SCAN_TIMEOUT=008 bash "$flat" --confirm --device test:device --output "$TMP/flat.png" > "$TMP/flat.out"
assert_contains "$TMP/flat.out" 'FLATBED_STATUS=PASS'
assert_contains "$TMP/flat.out" 'ADF_STATUS=NOT_TESTED'
assert_contains "$TMP/flat.out" 'SOURCE_OPTION=source'
assert_contains "$SCANIMAGE_CALLS" '-d test:device --source=Flatbed --all-options'
assert_contains "$SCANIMAGE_CALLS" '-d test:device --source=Flatbed --format=png --output-file='
[[ $(wc -l < "$SCANIMAGE_CALLS") == 3 ]] || fail 'flatbed did not discover, confirm, and scan exactly once'
cmp "$TMP/valid.png" "$TMP/flat.png" || fail 'unexpected flatbed output'

: > "$SCANIMAGE_CALLS"
SCANIMAGE_MODE=alternate bash "$adf" --confirm --device test:device --output-dir "$TMP/adf" > "$TMP/adf.out"
assert_contains "$TMP/adf.out" 'ADF_STATUS=PASS'
assert_contains "$TMP/adf.out" 'FLATBED_STATUS=NOT_TESTED'
assert_contains "$TMP/adf.out" 'SOURCE_OPTION=scan-source'
assert_contains "$TMP/adf.out" 'PAGE_COUNT=2'
assert_contains "$SCANIMAGE_CALLS" '-d test:device --scan-source=ADF --all-options'
assert_contains "$SCANIMAGE_CALLS" '-d test:device --scan-source=ADF --format=png --batch='
[[ $(wc -l < "$SCANIMAGE_CALLS") == 3 ]] || fail 'ADF did not discover, confirm, and scan exactly once'
for page in 0001 0002; do
    cmp "$TMP/valid.png" "$TMP/adf/page-$page.png" || fail "unexpected ADF page $page"
done
SCANIMAGE_MODE=one-page bash "$adf" --confirm --device test:device --output-dir "$TMP/adf-single" > "$TMP/adf-single.out"
assert_contains "$TMP/adf-single.out" 'PAGE_COUNT=1'
pass 'flatbed and ADF select and confirm the device-declared option before scanning'

for mode in no-flatbed inactive; do
    : > "$SCANIMAGE_CALLS"
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$flat" --confirm --device test:device --output "$TMP/refused.png"
    assert_contains "$TMP/$mode.out" 'Cannot confirm Flatbed'
    [[ $(wc -l < "$SCANIMAGE_CALLS") == 1 ]] || fail "extra scanimage calls after $mode"
done
for mode in no-adf rejected reverted changed-option; do
    : > "$SCANIMAGE_CALLS"
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$adf" --confirm --device test:device --output-dir "$TMP/refused-adf"
    case "$mode" in
        no-adf) assert_contains "$TMP/$mode.out" 'Cannot confirm ADF' ;;
        rejected) assert_contains "$TMP/$mode.out" 'rejected the requested ADF source' ;;
        *) assert_contains "$TMP/$mode.out" 'source confirmation changed' ;;
    esac
    assert_not_contains "$SCANIMAGE_CALLS" '--batch='
    assert_not_contains "$SCANIMAGE_CALLS" '--scan-source='
    [[ $(wc -l < "$SCANIMAGE_CALLS") -le 2 ]] || fail "extra scanimage calls after $mode"
done
[[ ! -e $TMP/refused.png && ! -e $TMP/refused-adf ]] || fail 'a refused scan was published'
pass 'unsupported, inactive, rejected, or reverted sources do not reach acquisition'

for mode in empty-flat markers-only bad-crc short-idat short-image; do
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$flat" --confirm --device test:device --output "$TMP/invalid.png"
    [[ ! -e $TMP/invalid.png ]] || fail "$mode left a flatbed output"
done
for mode in no-pages bad-second-page scan-error; do
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$adf" --confirm --device test:device --output-dir "$TMP/invalid-adf"
    [[ ! -e $TMP/invalid-adf ]] || fail "$mode published ADF pages"
done
assert_contains "$TMP/no-pages.out" 'produced no ADF pages'
assert_contains "$TMP/bad-second-page.out" 'page-0002.png'
assert_contains "$TMP/scan-error.out" 'scanimage failed (exit 9)'
pass 'only complete PNG output is accepted and ADF requires at least one page'

for mode in discovery-timeout probe-timeout scan-timeout; do
    : > "$SCANIMAGE_CALLS"
    SCAN_TIMEOUT=1 SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" \
        timeout --kill-after=1s 6s bash "$adf" --confirm --device test:device --output-dir "$TMP/timed-out-adf"
    case "$mode" in
        discovery-timeout) assert_contains "$TMP/$mode.out" 'Cannot query SANE device options' ;;
        probe-timeout) assert_contains "$TMP/$mode.out" 'rejected the requested ADF source' ;;
        scan-timeout) assert_contains "$TMP/$mode.out" 'scanimage failed (exit 137)' ;;
    esac
    if [[ $mode != scan-timeout ]]; then
        assert_not_contains "$SCANIMAGE_CALLS" '--batch='
    fi
    [[ ! -e $TMP/timed-out-adf ]] || fail "$mode published ADF pages"
done
pass 'real timeout bounds discovery, confirmation, and an acquisition that ignores TERM'

# Refuse a symlink output target instead of following it.
printf 'sentinel\n' > "$TMP/sentinel"
ln -s "$TMP/sentinel" "$TMP/link.png"
if PATH="$TMP/bin:$PATH" SCANIMAGE_CALLS="$TMP/scanimage-calls" ONECLOUD_CONFIG="$TMP/scan.conf" SCAN_TIMEOUT=10 bash "$ROOT/src/scan/scan-flat.sh" --confirm --device test:device --output "$TMP/link.png" > "$TMP/link.out" 2>&1; then
    fail 'flatbed accepted a symlink output'
fi
assert_contains "$TMP/link.out" "STATUS=FAIL"
assert_contains "$TMP/sentinel" "sentinel"
pass 'flatbed refuses symlink output'

printf 'not a pdf\n' > "$TMP/a.pdf"
printf 'not a pdf\n' > "$TMP/b.pdf"
mkdir -p "$TMP/no-pdfunite"
ln -s "$(command -v bash)" "$TMP/no-pdfunite/bash"
if PATH="$TMP/no-pdfunite" bash "$ROOT/src/scan/pdf-merge.sh" "$TMP/out.pdf" "$TMP/a.pdf" "$TMP/b.pdf" > "$TMP/pdf-missing.out" 2>&1; then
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