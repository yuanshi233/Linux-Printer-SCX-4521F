#!/usr/bin/env bash
# Record the target build environment. Actual command output is authoritative.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ONECLOUD_PROJECT_ROOT=${ONECLOUD_PROJECT_ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

run_command() {
    local id=$1 command=$2 output status
    output=$(eval "$command" 2>&1) && status=PASS || status=FAIL
    printf '%s=%s\n' "$id" "$status"
    printf 'COMMAND: %s\nOUTPUT:\n%s\n' "$command" "$output"
    printf '%s\n' '---'
}

printf '%s\n' '{'
printf '  "generated_at": "%s",\n' "$(timestamp_iso8601)"
printf '  "hostname": "%s",\n' "$(json_escape "$(uname -n)")"
printf '  "commands": [\n'
commands=(
    'dpkg --print-architecture'
    'dpkg --print-foreign-architectures'
    'gcc -dumpmachine'
    'getconf LONG_BIT'
)
first=1
for command in "${commands[@]}"; do
    output=$(eval "$command" 2>&1) && status=PASS || status=FAIL
    (( first )) || printf ',\n'
    first=0
    printf '    {"command": "%s", "status": "%s", "output": "%s"}' \
        "$(json_escape "$command")" "$status" "$(json_escape "$output")"
done
printf '\n  ]\n}\n'