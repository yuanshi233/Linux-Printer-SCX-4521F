#!/usr/bin/env bash
# Read-only CUPS/IPP observation. This script never submits a print job.
set -uo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=../lib/common.sh
. "$SCRIPT_DIR/../lib/common.sh"

usage() {
    cat <<'USAGE'
Usage: ipp-status.sh [--host HOST] [--port PORT] [--queue NAME] [--timeout SECONDS]

Checks the local CUPS TCP port, IPP scheduler reachability, and one queue.
Statuses are DETECTED, FAIL, or NOT_TESTED. CLIENT_PRINT remains NOT_TESTED.

Environment:
  CUPS_HOST                  CUPS host (default: 127.0.0.1)
  CUPS_PORT                  CUPS IPP port (default: 631)
  CUPS_QUEUE                 Queue name to inspect (default: unset)
  CUPS_PROBE_TIMEOUT         Probe timeout in seconds (default: 2)
  ONECLOUD_CUPS_PORT_PROBE   Optional test probe executable: HOST PORT
USAGE
}

load_config || { printf 'CONFIG_STATUS=FAIL\n'; exit 78; }
CUPS_HOST="${CUPS_HOST:-127.0.0.1}"
CUPS_PORT="${CUPS_PORT:-631}"
CUPS_QUEUE="${CUPS_QUEUE:-}"
CUPS_PROBE_TIMEOUT="${CUPS_PROBE_TIMEOUT:-2}"

while (($# > 0)); do
    case "$1" in
        --host)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            CUPS_HOST="$2"
            shift 2
            ;;
        --port)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            CUPS_PORT="$2"
            shift 2
            ;;
        --queue)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            CUPS_QUEUE="$2"
            shift 2
            ;;
        --timeout)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            CUPS_PROBE_TIMEOUT="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'Unknown argument: %s\n' "$1" >&2
            usage >&2
            exit 64
            ;;
    esac
done

if [[ ! "$CUPS_HOST" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]]; then
    printf 'Invalid CUPS host: %s\n' "$CUPS_HOST" >&2
    exit 64
fi
if [[ ! "$CUPS_PORT" =~ ^[0-9]+$ ]]; then
    printf 'Invalid CUPS port: %s\n' "$CUPS_PORT" >&2
    exit 64
fi
if [[ ! "$CUPS_PROBE_TIMEOUT" =~ ^[0-9]+$ ]]; then
    printf 'Invalid probe timeout: %s\n' "$CUPS_PROBE_TIMEOUT" >&2
    exit 64
fi
port_number=$((10#$CUPS_PORT))
timeout_seconds=$((10#$CUPS_PROBE_TIMEOUT))
if ((port_number < 1 || port_number > 65535)); then
    printf 'CUPS port out of range: %s\n' "$CUPS_PORT" >&2
    exit 64
fi
if ((timeout_seconds < 1 || timeout_seconds > 60)); then
    printf 'Probe timeout must be between 1 and 60 seconds\n' >&2
    exit 64
fi
if [[ -n "$CUPS_QUEUE" && ! "$CUPS_QUEUE" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]; then
    printf 'Invalid CUPS queue name: %s\n' "$CUPS_QUEUE" >&2
    exit 64
fi

port_status=NOT_TESTED
ipp_status=NOT_TESTED
queue_status=NOT_TESTED
endpoint="${CUPS_HOST}:${CUPS_PORT}"

if [[ -n "${ONECLOUD_CUPS_PORT_PROBE:-}" ]]; then
    if "$ONECLOUD_CUPS_PORT_PROBE" "$CUPS_HOST" "$CUPS_PORT" >/dev/null 2>&1; then
        port_status=DETECTED
    else
        port_status=FAIL
    fi
elif command -v timeout >/dev/null 2>&1; then
    if timeout "$timeout_seconds" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ \
        "$CUPS_HOST" "$CUPS_PORT" >/dev/null 2>&1; then
        port_status=DETECTED
    else
        port_status=FAIL
    fi
fi

if ! command -v lpstat >/dev/null 2>&1; then
    ipp_status=NOT_TESTED
    queue_status=NOT_TESTED
else
    if command -v timeout >/dev/null 2>&1; then
        ipp_rc=0
        ipp_output="$(timeout "$timeout_seconds" env LC_ALL=C lpstat -h "$endpoint" -r 2>&1)" || ipp_rc=$?
    else
        ipp_rc=0
        ipp_output="$(env LC_ALL=C lpstat -h "$endpoint" -r 2>&1)" || ipp_rc=$?
    fi
    if ((ipp_rc == 0)) && [[ "$ipp_output" == *"scheduler is running"* ]]; then
        ipp_status=DETECTED
    else
        ipp_status=FAIL
    fi

    if [[ -z "$CUPS_QUEUE" ]]; then
        queue_status=NOT_TESTED
    else
        if command -v timeout >/dev/null 2>&1; then
            timeout "$timeout_seconds" env LC_ALL=C lpstat -h "$endpoint" -p "$CUPS_QUEUE" \
                >/dev/null 2>&1
            queue_rc=$?
        else
            env LC_ALL=C lpstat -h "$endpoint" -p "$CUPS_QUEUE" >/dev/null 2>&1
            queue_rc=$?
        fi
        if ((queue_rc == 0)); then
            queue_status=DETECTED
        else
            queue_status=FAIL
        fi
    fi
fi

printf 'CUPS_HOST=%s\n' "$CUPS_HOST"
printf 'CUPS_PORT=%s\n' "$CUPS_PORT"
printf 'CUPS_QUEUE=%s\n' "$CUPS_QUEUE"
printf 'CUPS_PORT_STATUS=%s\n' "$port_status"
printf 'IPP_REACHABILITY=%s\n' "$ipp_status"
printf 'QUEUE_EXISTS=%s\n' "$queue_status"
printf 'CLIENT_PRINT=NOT_TESTED\n'
printf 'NOTE=CUPS/IPP detection is not client print success and submits no job\n'

if [[ "$port_status" == FAIL || "$ipp_status" == FAIL || "$queue_status" == FAIL ]]; then
    exit 1
fi
if [[ "$port_status" == NOT_TESTED || "$ipp_status" == NOT_TESTED || "$queue_status" == NOT_TESTED ]]; then
    exit 2
fi
exit 0