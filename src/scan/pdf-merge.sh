#!/usr/bin/env bash
# Merge only explicitly supplied PDFs. Never installs packages.
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: pdf-merge.sh OUTPUT.pdf INPUT1.pdf INPUT2.pdf [...]

Uses pdfunite when installed. If unavailable, creates no output and returns
STATUS=NOT_TESTED; no package installation is attempted.
USAGE
}

if (($# < 3)); then
    usage >&2
    exit 64
fi
if [[ "$1" == -h || "$1" == --help ]]; then
    usage
    exit 0
fi
OUTPUT=$1
shift
for input in "$@"; do
    if [[ ! -f "$input" || ! -r "$input" ]]; then
        printf 'STATUS=FAIL\nNOTE=Input PDF is missing or unreadable: %s\n' "$input" >&2
        exit 1
    fi
done
if ! command -v pdfunite >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\n'
    printf 'NOTE=pdfunite is unavailable; no merge attempted and no package installed.\n'
    exit 2
fi

tmp="${OUTPUT}.tmp.$$"
trap 'rm -f -- "$tmp"' EXIT
pdfunite -- "$@" "$tmp"
mv -f -- "$tmp" "$OUTPUT"
trap - EXIT
printf 'STATUS=PASS\nOUTPUT=%s\n' "$OUTPUT"
