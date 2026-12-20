#!/usr/bin/env bash
set -euo pipefail
ROOT=${ROOT_DIR:-$(pwd)}
TMP_ROOT=$(mktemp -d)
TMP="$TMP_ROOT/private"
mkdir -p "$TMP"
chmod 0700 "$TMP"
export ONECLOUD_TRUSTED_TEST_ROOT="$TMP"
unset OCP_USB_SYSFS_ROOT
export USB_SYSFS_ROOT="$TMP/empty-usb-root"
mkdir -p "$USB_SYSFS_ROOT"
export ONECLOUD_LOG_TO_FILE=0
trap 'rm -rf -- "$TMP_ROOT"' EXIT
export OCP_ROOT="$TMP/root"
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

mkdir -p "$TMP/usb" "$TMP/usb-target/1-1" "$TMP/bin"
ln -s "$TMP/usb-target/1-1" "$TMP/usb/1-1"
printf '04e8\n' > "$TMP/usb/1-1/idVendor"
printf '3419\n' > "$TMP/usb/1-1/idProduct"
printf 'none\n' > "$TMP/empty-usb"
USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb.out" || fail "USB fixture"
grep -Fxq $'USB_DEVICE\tsource=sysfs path=1-1' "$TMP/usb.out" || fail 'USB sysfs record changed'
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
if [[ ${LSUSB_MANY_DEVICES:-0} == 1 ]]; then
    # Fill the pipe after the first match so an early grep -q closes it too soon.
    awk 'BEGIN { for (i = 0; i < 32768; ++i) printf "Bus %03d Device %03d: ID 1d6b:0002 Linux Foundation root hub\n", 2 + int(i / 127), 1 + i % 127 }'
fi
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
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT="$TMP/missing-usb" \
    bash "$ROOT/src/scan/sane-detect.sh" > "$TMP/sane.out" || fail "sane layers fixture"
assert_contains "$TMP/sane.out" "USB_DETECTION=DETECTED"
assert_contains "$TMP/sane.out" "SANE_FIND_SCANNER=DETECTED"
assert_contains "$TMP/sane.out" "SANE_ENUMERATION=DETECTED"
assert_contains "$TMP/sane.out" "SCAN_FLAT=NOT_TESTED"
assert_contains "$TMP/sane.out" "SCAN_ADF=NOT_TESTED"
pass 'four scan levels remain independent'

for tool in usb-detect sane-detect; do
    PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT='' LSUSB_MANY_DEVICES=1 \
        bash "$ROOT/src/scan/$tool.sh" > "$TMP/$tool-large.out" || fail "$tool missed the first device in large lsusb output"
    grep -Fxq 'USB_DETECTION=DETECTED' "$TMP/$tool-large.out" || fail "$tool did not report live USB detection"
done
grep -Fxq 'USB_DEVICE source=lsusb' "$TMP/usb-detect-large.out" || fail 'USB live lsusb record changed'
pass 'live USB detection drains large lsusb output after the first match'

"$TMP/bin/lsusb" > "$TMP/usb.snapshot"
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT="$TMP/usb.snapshot" \
    bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb-snapshot.out" || fail 'USB snapshot was not detected'
grep -Fxq 'USB_DEVICE source=lsusb-snapshot' "$TMP/usb-snapshot.out" || fail 'USB snapshot record changed'
rc=0
PATH="$TMP/bin:$PATH" USB_SYSFS_ROOT="$TMP/empty" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" \
    bash "$ROOT/src/scan/usb-detect.sh" > "$TMP/usb-snapshot-empty.out" || rc=$?
[[ $rc == 1 ]] || fail 'a readable non-matching snapshot did not suppress live lsusb'
assert_contains "$TMP/usb-snapshot-empty.out" 'USB_DETECTION=NOT_TESTED'
pass 'readable snapshots take precedence over live lsusb'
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
case "$SCANIMAGE_MODE" in
    alternate|advanced) option=scan-source ;;
esac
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
            padded-adf) printf '    --source Flatbed| ADF|ADF  [Flatbed]\n' ;;
            advanced) printf '    --scan-source Flatbed|ADF [Flatbed] [advanced]\n' ;;
            inactive) printf '    --source Flatbed|ADF [inactive]\n' ;;
            discovery-timeout) exec sleep 15 ;;
            *) printf '    --%s Flatbed|ADF [Flatbed]\n' "$option" ;;
        esac
    else
        case "$SCANIMAGE_MODE" in
            rejected) exit 9 ;;
            reverted) printf '    --%s Flatbed|ADF [Flatbed]\n' "$option" ;;
            changed-option) printf '    --source Flatbed|ADF [Flatbed]\n    --scan-source Flatbed|ADF [ADF]\n' ;;
            advanced) printf '    --scan-source Flatbed|ADF [%s] [advanced]\n' "$source" ;;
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
        # Interpret the batch template the same way as scanimage.
        # shellcheck disable=SC2059
        {
            printf -v first_page "$batch" 1
            printf -v second_page "$batch" 2
        }
        cp "$SCANIMAGE_FIXTURES/valid.png" "$first_page"
        case "$SCANIMAGE_MODE" in
            one-page) exit 0 ;;
            bad-second-page) cp "$SCANIMAGE_FIXTURES/short-idat.png" "$second_page" ;;
            scan-error) exit 9 ;;
            scan-timeout) trap '' TERM; exec sleep 15 ;;
            late-conflict)
                mkdir -- "$SCANIMAGE_CONFLICT/page-0002.png"
                cp "$SCANIMAGE_FIXTURES/valid.png" "$second_page"
                ;;
            *) cp "$SCANIMAGE_FIXTURES/valid.png" "$second_page" ;;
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
flat_output="$TMP/flat-destination/flat.png"
TMPDIR="$TMP" SCAN_TIMEOUT=008 bash "$flat" --confirm --device test:device --output "$flat_output" > "$TMP/flat.out"
assert_contains "$TMP/flat.out" 'FLATBED_STATUS=PASS'
assert_contains "$TMP/flat.out" 'ADF_STATUS=NOT_TESTED'
assert_contains "$TMP/flat.out" 'SOURCE_OPTION=source'
assert_contains "$SCANIMAGE_CALLS" '-d test:device --source=Flatbed --all-options'
assert_contains "$SCANIMAGE_CALLS" "-d test:device --source=Flatbed --format=png --output-file=${flat_output%/*}/.onecloud-flat-work."
[[ $(wc -l < "$SCANIMAGE_CALLS") == 3 ]] || fail 'flatbed did not discover, confirm, and scan exactly once'
cmp "$TMP/valid.png" "$flat_output" || fail 'unexpected flatbed output'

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
mkdir -m 0700 "$TMP/adf-single"
SCANIMAGE_MODE=one-page bash "$adf" --confirm --device test:device --output-dir "$TMP/adf-single/." > "$TMP/adf-single.out"
assert_contains "$TMP/adf-single.out" 'PAGE_COUNT=1'
[[ $(stat -c %a "$TMP/adf-single") == 700 ]] || fail 'ADF changed existing output directory mode'
SCANIMAGE_MODE=advanced bash "$adf" --confirm --device test:device --output-dir "$TMP/adf-advanced" > "$TMP/adf-advanced.out"
assert_contains "$TMP/adf-advanced.out" 'SOURCE_OPTION=scan-source'
pass 'flatbed and ADF select and confirm the exact device-declared option before scanning'

: > "$SCANIMAGE_CALLS"
SCANIMAGE_MODE=one-page expect_failure "$TMP/adf-existing.out" \
    bash "$adf" --confirm --device test:device --output-dir "$TMP/adf/"
assert_contains "$TMP/adf-existing.out" 'Output directory is not empty'
assert_not_contains "$SCANIMAGE_CALLS" '--batch='
for page in 0001 0002; do
    cmp "$TMP/valid.png" "$TMP/adf/page-$page.png" || fail "existing ADF page $page changed"
done
pass 'ADF refuses to mix pages from different batches'

mkdir "$TMP/adf-conflict"
SCANIMAGE_MODE=late-conflict SCANIMAGE_CONFLICT="$TMP/adf-conflict" expect_failure "$TMP/adf-conflict.out" \
    bash "$adf" --confirm --device test:device --output-dir "$TMP/adf-conflict"
assert_contains "$TMP/adf-conflict.out" 'Validated ADF batch could not be stored'
[[ -d $TMP/adf-conflict/page-0002.png && ! -e $TMP/adf-conflict/page-0001.png ]] || fail 'failed publication left a partial ADF batch'
pass 'ADF publication leaves existing contents alone if the destination fills during acquisition'

mkdir "$TMP/adf-target"
ln -s "$TMP/adf-target" "$TMP/adf-link"
: > "$SCANIMAGE_CALLS"
expect_failure "$TMP/adf-link.out" bash "$adf" --confirm --device test:device --output-dir "$TMP/adf-link//././"
assert_contains "$TMP/adf-link.out" 'Refusing symlink'
assert_not_contains "$SCANIMAGE_CALLS" '--batch='
[[ -L $TMP/adf-link && -z $(find "$TMP/adf-target" -mindepth 1 -print) ]] || fail 'ADF wrote through a symlink output'
SCANIMAGE_MODE=one-page bash "$adf" --confirm --device test:device --output-dir "$TMP/100%% complete/pages" > "$TMP/adf-percent.out"
assert_contains "$TMP/adf-percent.out" 'PAGE_COUNT=1'
cmp "$TMP/valid.png" "$TMP/100%% complete/pages/page-0001.png" || fail 'ADF lost a page in a directory containing percent signs'
pass 'ADF handles literal percent signs and rejects symlink output with trailing dots'

for mode in no-flatbed inactive; do
    : > "$SCANIMAGE_CALLS"
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$flat" --confirm --device test:device --output "$TMP/refused.png"
    assert_contains "$TMP/$mode.out" 'Cannot confirm Flatbed'
    [[ $(wc -l < "$SCANIMAGE_CALLS") == 1 ]] || fail "extra scanimage calls after $mode"
done
for mode in no-adf padded-adf rejected reverted changed-option; do
    : > "$SCANIMAGE_CALLS"
    SCANIMAGE_MODE=$mode expect_failure "$TMP/$mode.out" bash "$adf" --confirm --device test:device --output-dir "$TMP/refused-adf"
    case "$mode" in
        no-adf|padded-adf) assert_contains "$TMP/$mode.out" 'Cannot confirm ADF' ;;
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
mkfifo "$TMP/pipe.png"
expect_failure "$TMP/flat-pipe.out" bash "$flat" --confirm --device test:device --output "$TMP/pipe.png"
[[ -p $TMP/pipe.png ]] || fail 'flatbed replaced a FIFO'
pass 'flatbed refuses symlink and non-regular file output'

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
set -euo pipefail
[[ $# == 4 && $1 == -- ]] || exit 9
[[ ${2##*/} == a.pdf && ${3##*/} == -b.pdf && -f $2 && -f $3 ]] || exit 9
printf '%%PDF-1.4\nfake merged pdf\n' > "$4"
[[ ${PDFUNITE_FAIL:-0} == 0 ]] || exit 9
[[ ${PDFUNITE_TRUNCATE:-0} == 1 ]] || printf 'startxref\n0\n%%%%EOF\r\n' >> "$4"
EOF
chmod +x "$TMP/bin/pdfunite"
pdf="$ROOT/src/scan/pdf-merge.sh"
bash "$pdf" --help > "$TMP/pdf-help.out"
assert_contains "$TMP/pdf-help.out" 'Usage: pdf-merge.sh'
mv -- "$TMP/b.pdf" "$TMP/-b.pdf"
(
    cd "$TMP"
    bash "$pdf" out.pdf a.pdf -b.pdf > "$TMP/pdf.out"
)
assert_contains "$TMP/pdf.out" 'STATUS=PASS'
assert_contains "$TMP/out.pdf" 'fake merged pdf'
printf 'original\n' > "$TMP/out.pdf"
PDFUNITE_FAIL=1 expect_failure "$TMP/pdf-failed.out" bash "$pdf" "$TMP/out.pdf" "$TMP/a.pdf" "$TMP/-b.pdf"
[[ $(cat "$TMP/out.pdf") == original ]] || fail 'failed PDF merge replaced existing output'
PDFUNITE_TRUNCATE=1 expect_failure "$TMP/pdf-truncated.out" bash "$pdf" "$TMP/out.pdf" "$TMP/a.pdf" "$TMP/-b.pdf"
assert_contains "$TMP/pdf-truncated.out" 'Merged PDF is missing its end marker'
[[ $(cat "$TMP/out.pdf") == original ]] || fail 'truncated PDF merge replaced existing output'
mkdir "$TMP/pdf-alias"
ln -s "$TMP/a.pdf" "$TMP/pdf-alias/a.pdf"
expect_failure "$TMP/pdf-input-alias.out" bash "$pdf" "$TMP/a.pdf" "$TMP/pdf-alias/a.pdf" "$TMP/-b.pdf"
assert_contains "$TMP/pdf-input-alias.out" 'Output aliases an input PDF'
[[ $(cat "$TMP/a.pdf") == 'not a pdf' ]] || fail 'PDF merge overwrote an aliased input'
mkfifo "$TMP/pipe.pdf"
expect_failure "$TMP/pdf-pipe.out" bash "$pdf" "$TMP/pipe.pdf" "$TMP/a.pdf" "$TMP/-b.pdf"
[[ -p $TMP/pipe.pdf ]] || fail 'PDF merge replaced a FIFO'
ln -s "$TMP/out.pdf" "$TMP/pdf-link.pdf"
expect_failure "$TMP/pdf-link.out" bash "$pdf" "$TMP/pdf-link.pdf" "$TMP/a.pdf" "$TMP/-b.pdf"
assert_contains "$TMP/pdf-link.out" 'Output must be a regular file'
[[ -L $TMP/pdf-link.pdf && $(cat "$TMP/out.pdf") == original ]] || fail 'PDF merge replaced a symlink or its target'
mkdir "$TMP/pdf-directory"
expect_failure "$TMP/pdf-directory.out" bash "$pdf" "$TMP/pdf-directory" "$TMP/a.pdf" "$TMP/-b.pdf"
[[ -z $(find "$TMP/pdf-directory" -mindepth 1 -print) ]] || fail 'merge output was published inside the target directory'
if compgen -G "$TMP/.onecloud-pdf.*" > /dev/null; then
    fail 'PDF staging directory was left behind'
fi
pass 'PDF merge uses explicit input paths and publishes only complete merges'

PATH="$TMP/bin:$PATH" AIRSANE_SERVICE_NAME=AirSane bash "$ROOT/src/scan/airsane-status.sh" > "$TMP/airsane.out" || true
assert_contains "$TMP/airsane.out" "CLIENT_DISCOVERY=NOT_TESTED"
assert_contains "$TMP/airsane.out" "CLIENT_SCAN=NOT_TESTED"
assert_contains "$TMP/airsane.out" "MOPRIA_SCAN_COMPATIBILITY=PENDING"
assert_not_contains "$TMP/airsane.out" "CLIENT_SCAN=PASS"
pass 'AirSane status does not imply scan success'

sane="$ROOT/src/scan/sane-detect.sh"
airsane="$ROOT/src/scan/airsane-status.sh"
SANE_PROBE_TIMEOUT=008 USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" bash "$sane" > "$TMP/sane-padded.out"
assert_contains "$TMP/sane-padded.out" 'USB_DETECTION=DETECTED'
AIRSANE_TIMEOUT=008 AIRSANE_PORT=08090 bash "$airsane" > "$TMP/airsane-padded.out"
assert_contains "$TMP/airsane-padded.out" 'AIRSANE_HTTP=DETECTED'
SANE_PROBE_TIMEOUT=18446744073709551617 expect_failure "$TMP/sane-overflow.out" bash "$sane"
AIRSANE_PORT=18446744073709551617 expect_failure "$TMP/airsane-overflow.out" bash "$airsane"
pass 'probe durations and ports use bounded decimal validation'

for cmd in find lsusb scanimage sane-find-scanner curl avahi-browse; do
    ln -sf "$(command -v "$cmd")" "$TMP/no-timeout/$cmd"
done
probe_rc=0
USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" PATH="$TMP/no-timeout" \
    bash "$sane" > "$TMP/sane-no-timeout.out" || probe_rc=$?
[[ $probe_rc == 2 ]] || fail "unbounded SANE probes returned $probe_rc"
assert_contains "$TMP/sane-no-timeout.out" 'SANE_FIND_SCANNER=NOT_TESTED'
assert_contains "$TMP/sane-no-timeout.out" 'SANE_ENUMERATION=NOT_TESTED'
probe_rc=0
PATH="$TMP/no-timeout" bash "$airsane" > "$TMP/airsane-no-timeout.out" || probe_rc=$?
[[ $probe_rc == 2 ]] || fail "unbounded AirSane probes returned $probe_rc"
assert_contains "$TMP/airsane-no-timeout.out" 'AIRSANE_HTTP=DETECTED'
assert_contains "$TMP/airsane-no-timeout.out" 'MDNS_ESCL_ANNOUNCEMENT=NOT_TESTED'
assert_contains "$TMP/airsane-no-timeout.out" 'LOCAL_SANE_ENUMERATION=NOT_TESTED'

cat > "$TMP/bin/scanimage" <<'EOF'
#!/usr/bin/env bash
trap '' TERM
exec sleep 15
EOF
probe_rc=0
SANE_PROBE_TIMEOUT=1 USB_SYSFS_ROOT="$TMP/usb" USB_LSUSB_SNAPSHOT="$TMP/empty-usb" \
    timeout --kill-after=1s 6s bash "$sane" > "$TMP/sane-hang.out" 2>&1 || probe_rc=$?
[[ $probe_rc == 1 ]] || fail "SANE enumeration ignoring TERM returned $probe_rc"
assert_contains "$TMP/sane-hang.out" 'SANE_ENUMERATION=FAIL'
probe_rc=0
AIRSANE_TIMEOUT=1 timeout --kill-after=1s 6s bash "$airsane" > "$TMP/airsane-hang.out" 2>&1 || probe_rc=$?
[[ $probe_rc == 2 ]] || fail "AirSane enumeration ignoring TERM returned $probe_rc"
assert_contains "$TMP/airsane-hang.out" 'LOCAL_SANE_ENUMERATION=NOT_TESTED'
pass 'read-only probes skip unavailable timeouts and stop commands that ignore TERM'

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