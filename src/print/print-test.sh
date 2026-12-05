#!/usr/bin/env bash
# Guarded print test. Refuses unless explicitly confirmed and enabled by config.
set -euo pipefail

QUEUE=${PRINT_TEST_QUEUE:-onecloud-scx4521f}
CONFIG=${ONECLOUD_CONFIG:-/etc/onecloud-printer/onecloud-printer.conf}
CONFIRM=0
[[ ${1:-} == '--confirm' ]] && CONFIRM=1

auto_print=${AUTO_PRINT_TEST:-0}
if [[ -z ${AUTO_PRINT_TEST:-} && -r "$CONFIG" ]]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
    auto_print=${AUTO_PRINT_TEST:-0}
fi

if (( ! CONFIRM )) || [[ "$auto_print" != 1 ]]; then
    printf 'STATUS=SKIPPED\n'
    printf 'NOTE=Requires --confirm and AUTO_PRINT_TEST=1; no print was sent.\n'
    exit 0
fi

if ! command -v lp >/dev/null 2>&1; then
    printf 'STATUS=NOT_TESTED\nNOTE=lp is unavailable; no print was sent.\n'
    exit 1
fi

printf 'STATUS=NOT_TESTED\n'
printf 'NOTE=Preflight passed; an operator must provide a printable file and explicitly invoke lp.\n'
printf 'COMMAND=lp -d %q <printable-file>\n' "$QUEUE"