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

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
    usage
    exit 0
fi
if (($# < 3)); then
    usage >&2
    exit 64
fi
OUTPUT=$1
shift
for input in "$@"; do
    if [[ ! -f "$input" || ! -r "$input" ]]; then
        printf 'STATUS=FAIL\nNOTE=Input PDF is missing or unreadable: %s\n' "$input" >&2
        exit 1
    fi
    if [[ $OUTPUT -ef $input ]]; then
        printf 'STATUS=FAIL\nNOTE=Output aliases an input PDF: %s\n' "$input" >&2
        exit 64
    fi
done
if ! command -v pdfunite >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\n'
    printf 'NOTE=pdfunite is unavailable; no merge attempted and no package installed.\n'
    exit 2
fi

if [[ -L $OUTPUT || ( -e $OUTPUT && ! -f $OUTPUT ) ]]; then
    printf 'STATUS=FAIL\nNOTE=Output must be a regular file: %s\n' "$OUTPUT" >&2
    exit 64
fi
work_dir=$(mktemp -d -- "$(dirname -- "$OUTPUT")/.onecloud-pdf.XXXXXX") || {
    printf 'STATUS=FAIL\nNOTE=Cannot stage merged PDF next to %s\n' "$OUTPUT" >&2
    exit 73
}
trap 'rm -rf -- "$work_dir"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
pdfunite -- "$@" "$work_dir/merged.pdf" || {
    rc=$?
    printf 'STATUS=FAIL\nNOTE=pdfunite failed (exit %s).\n' "$rc" >&2
    exit "$rc"
}
# pdfunite can exit successfully even when writing the trailer fails.
if ! tail -c 7 -- "$work_dir/merged.pdf" | grep -Ex $'%%EOF\r?' >/dev/null; then
    printf 'STATUS=FAIL\nNOTE=Merged PDF is missing its end marker.\n' >&2
    exit 74
fi
if ! mv -fT -- "$work_dir/merged.pdf" "$OUTPUT"; then
    printf 'STATUS=FAIL\nNOTE=Merged PDF could not be stored: %s\n' "$OUTPUT" >&2
    exit 74
fi
printf 'STATUS=PASS\nOUTPUT=%s\n' "$OUTPUT"
