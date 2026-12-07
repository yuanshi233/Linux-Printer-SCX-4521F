#!/usr/bin/env bash
# Private helpers for the scan tools.

scan_decimal_in_range() {
    local value=$1 max=$2
    value=${value#"${value%%[!0]*}"}
    [[ $value =~ ^[1-9][0-9]*$ && ${#value} -le ${#max} ]] && (( value <= max )) || return 1
    printf '%s\n' "$value"
}

scan_with_timeout() {
    local seconds=$1
    shift
    timeout --kill-after=1s "${seconds}s" "$@"
}

scanimage_bounded() {
    LC_ALL=C scan_with_timeout "$TIMEOUT" scanimage -d "$DEVICE" "$@" </dev/null
}

scan_source_matches() {
    local options=$1 option=$2 desired=$3 check_current=${4:-0}
    local line current value found=0
    local -a values
    # scanimage prints one separating space and may append an advanced marker.
    local descriptor="^[[:blank:]]*--${option} ([^[]+) \[([^][]+)\]( \[advanced\])?[[:blank:]]*$"
    while IFS= read -r line; do
        [[ $line =~ $descriptor ]] || continue
        (( found == 0 )) || return 1
        found=1
        current=${BASH_REMATCH[2]}
        [[ $current != inactive && $current != hardware ]] || return 1
        (( ! check_current )) || [[ $current == "$desired" ]] || return 1
        IFS='|' read -r -a values <<<"${BASH_REMATCH[1]}"
    done <<<"$options"
    (( found )) || return 1
    for value in "${values[@]}"; do
        [[ $value != "$desired" ]] || return 0
    done
    return 1
}

confirm_scan_source() {
    local desired=$1 options option
    if ! options=$(scanimage_bounded --all-options); then
        printf 'Cannot query SANE device options\n'
        return 1
    fi
    for option in source scan-source; do
        if scan_source_matches "$options" "$option" "$desired"; then
            # The bracketed value is the readback after applying this exact option.
            if ! options=$(scanimage_bounded "--$option=$desired" --all-options); then
                printf 'SANE device rejected the requested %s source\n' "$desired"
                return 1
            fi
            if ! scan_source_matches "$options" "$option" "$desired" 1; then
                printf '%s source confirmation changed during the device probe\n' "$desired"
                return 1
            fi
            printf '%s\n' "$option"
            return 0
        fi
    done
    printf 'Cannot confirm %s in the device-declared SANE source values\n' "$desired"
    return 1
}

validate_png() {
    [[ -f $1 && ! -L $1 ]] || return 1
    python3 - "$1" <<'PY'
import struct
import sys
import zlib


def read_exact(stream, size):
    data = stream.read(size)
    if len(data) != size:
        raise ValueError
    return data


def validate(stream):
    if read_exact(stream, 8) != b"\x89PNG\r\n\x1a\n":
        raise ValueError
    length, kind = struct.unpack(">I4s", read_exact(stream, 8))
    if (length, kind) != (13, b"IHDR"):
        raise ValueError
    header = read_exact(stream, length)
    if zlib.crc32(header, zlib.crc32(kind)) != int.from_bytes(read_exact(stream, 4), "big"):
        raise ValueError
    width, height, depth, color, compression, filter_method, interlace = struct.unpack(
        ">IIBBBBB", header
    )
    # scanimage writes non-interlaced grayscale or RGB PNGs.
    depths = {0: (1, 2, 4, 8, 16), 2: (8, 16)}
    if (not 0 < width < 2**31 or not 0 < height < 2**31
            or depth not in depths.get(color, ()) or (compression, filter_method, interlace) != (0, 0, 0)):
        raise ValueError
    channels = 1 if color == 0 else 3
    row_size = 1 + (width * channels * depth + 7) // 8
    expected_size = row_size * height
    decoded_size = 0
    pixels = zlib.decompressobj()
    idat_seen = False
    idat_closed = False
    while True:
        remaining, kind = struct.unpack(">I4s", read_exact(stream, 8))
        if remaining >= 2**31 or not (kind.isalpha() and kind[2:3].isupper()):
            raise ValueError
        if kind == b"IEND":
            if remaining or not pixels.eof or decoded_size != expected_size:
                raise ValueError
        elif kind == b"IDAT":
            if idat_closed:
                raise ValueError
            idat_seen = True
        elif kind[:1].isupper():
            raise ValueError
        else:
            idat_closed = idat_seen

        crc = zlib.crc32(kind)
        while remaining:
            data = read_exact(stream, min(remaining, 65536))
            remaining -= len(data)
            crc = zlib.crc32(data, crc)
            if kind == b"IDAT":
                while data:
                    decoded = pixels.decompress(data, 65536)
                    filters = decoded[(-decoded_size) % row_size :: row_size]
                    decoded_size += len(decoded)
                    if pixels.unused_data or decoded_size > expected_size or any(f > 4 for f in filters):
                        raise ValueError
                    data = pixels.unconsumed_tail

        if crc != int.from_bytes(read_exact(stream, 4), "big"):
            raise ValueError
        if kind == b"IEND":
            if stream.read(1):
                raise ValueError
            return


try:
    with open(sys.argv[1], "rb") as stream:
        validate(stream)
except (OSError, ValueError, zlib.error):
    sys.exit(1)
PY
}
