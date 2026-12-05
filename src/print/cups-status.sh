#!/usr/bin/env bash
# Report CUPS layers independently. A running daemon is not a print success.
set -euo pipefail

state() {
    local label=$1 value=$2
    printf '%s=%s\n' "$label" "$value"
}

if command -v cupsd >/dev/null 2>&1 || command -v systemctl >/dev/null 2>&1; then
    state CUPS_INSTALLED DETECTED
else
    state CUPS_INSTALLED NOT_TESTED
fi

if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet cups 2>/dev/null; then
    state CUPS_RUNNING PASS
elif command -v pgrep >/dev/null 2>&1 && pgrep -x cupsd >/dev/null 2>&1; then
    state CUPS_RUNNING PASS
else
    state CUPS_RUNNING FAIL
fi

if command -v lpstat >/dev/null 2>&1; then
    if queues=$(lpstat -p 2>/dev/null); then
        if [[ -n "$queues" ]]; then
            state CUPS_QUEUES DETECTED
            printf '%s\n' "$queues"
        else
            state CUPS_QUEUES NOT_TESTED
        fi
    else
        state CUPS_QUEUES FAIL
    fi
else
    state CUPS_QUEUES NOT_TESTED
fi

state CLIENT_PRINT_SUCCESS NOT_TESTED