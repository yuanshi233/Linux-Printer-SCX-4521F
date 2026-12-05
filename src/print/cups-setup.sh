#!/usr/bin/env bash
# Queue setup is dry-run by default and never installs packages.
set -euo pipefail

APPLY=0
QUEUE='onecloud-scx4521f'
PPD=''

usage() {
    printf 'Usage: %s [--apply --queue NAME --ppd PATH]\n' "$0" >&2
}

while (( $# )); do
    case "$1" in
        --apply) APPLY=1 ;;
        --queue) [[ $# -ge 2 ]] || { usage; exit 2; }; QUEUE=$2; shift ;;
        --ppd) [[ $# -ge 2 ]] || { usage; exit 2; }; PPD=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage; exit 2 ;;
    esac
    shift
done

missing=()
for cmd in lpadmin lpstat; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
[[ -n "$PPD" && -r "$PPD" ]] || missing+=("readable PPD path")

printf 'QUEUE=%s\n' "$QUEUE"
printf 'PPD=%s\n' "${PPD:-<not supplied>}"
printf 'MODE=%s\n' "$([[ $APPLY -eq 1 ]] && printf apply || printf dry-run)"

if (( ${#missing[@]} )); then
    printf 'DEPENDENCIES_MISSING=%s\n' "${missing[*]}"
    printf 'STATUS=NOT_TESTED\n'
    if (( APPLY )); then
        printf 'NOTE=Queue was not created; printing remains NOT_TESTED.\n'
        exit 1
    fi
    exit 0
fi

if (( ! APPLY )); then
    printf 'STATUS=NOT_TESTED\n'
    printf 'NOTE=Dry run only; no queue changes were made.\n'
    exit 0
fi

if lpstat -p "$QUEUE" >/dev/null 2>&1; then
    printf 'STATUS=SKIPPED\n'
    printf 'NOTE=Queue already exists; it was not replaced.\n'
    exit 0
fi

lpadmin -p "$QUEUE" -E -v file:///dev/null -P "$PPD"
printf 'STATUS=DETECTED\n'
printf 'NOTE=Queue creation was attempted; actual printing remains NOT_TESTED.\n'