#!/usr/bin/env bash
# Guarded print test. Refuses unless explicitly confirmed and enabled by config.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
if [[ -f "$LIB_DIR/lib/common.sh" ]]; then COMMON_LIB="$LIB_DIR/lib/common.sh"; else COMMON_LIB="$SCRIPT_DIR/../lib/common.sh"; fi
# shellcheck source=../lib/common.sh
. "$COMMON_LIB"
umask 027

QUEUE=${PRINT_TEST_QUEUE:-onecloud-scx4521f}
CONFIRM=0
[[ ${1:-} == '--confirm' ]] && CONFIRM=1

load_config || { printf 'STATUS=FAIL\nNOTE=Invalid configuration; no print was sent.\n'; exit 78; }
auto_print=$AUTO_PRINT_TEST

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