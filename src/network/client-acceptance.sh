#!/usr/bin/env bash
# Read-only acceptance matrix. This script has no print execution path.
set -u

usage() {
    cat <<'USAGE'
Usage: client-acceptance.sh [--list]

Default and --list are read-only. Actual printing must be an explicit,
human-run action on an independent client. This repository script never runs
that action and refuses --execute-print.
USAGE
}

print_matrix() {
    cat <<'MATRIX'
item|platform|layer|criterion|status
WINDOWS_IPP_CONNECT|Windows|IPP|Add the printer by explicit IPP queue URL|NOT_TESTED
WINDOWS_PRINT|Windows|client print|One job is physically printed and collected|NOT_TESTED
ANDROID_MOPRIA_DISCOVERY|Android|Mopria/mDNS|Mopria Print Service discovers the advertised IPP queue|NOT_TESTED
ANDROID_MOPRIA_PRINT|Android|client print|One document prints successfully through Mopria|NOT_TESTED
IOS_MACOS_AIRPRINT_DISCOVERY|iOS/macOS|AirPrint/Bonjour|AirPrint discovers the advertised IPP queue|NOT_TESTED
IOS_MACOS_AIRPRINT_PRINT|iOS/macOS|client print|One document prints successfully through AirPrint|NOT_TESTED
LINUX_IPP_CONNECT|Linux|IPP|CUPS adds the queue by explicit URI or supported discovery|NOT_TESTED
LINUX_PRINT|Linux|client print|One job is physically printed through the client CUPS setup|NOT_TESTED
NOTE|shared|boundary|CUPS startup, IPP reachability, and Avahi publication are not print PASS|NOT_TESTED
NOTE|Windows|scope|Automatic discovery through WSD is not claimed or required by this baseline|NOT_TESTED
MATRIX
}

case "${1:-}" in
    ""|--list)
        if (($# > 1)); then
            usage >&2
            exit 64
        fi
        print_matrix
        ;;
    -h|--help)
        usage
        ;;
    --execute-print|--execute)
        printf 'REFUSED: actual client printing requires a separate explicit client-side test.\n' >&2
        exit 3
        ;;
    *)
        printf 'Unknown argument: %s\n' "$1" >&2
        usage >&2
        exit 64
        ;;
esac