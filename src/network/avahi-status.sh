#!/usr/bin/env bash
# Read-only Avahi/DNS-SD publication check. This script never prints or scans.
set -uo pipefail

usage() {
    cat <<'USAGE'
Usage: avahi-status.sh [--name NAME] [--type TYPE] [--timeout SECONDS]

Checks whether the named IPP service is published through Avahi.
Publication is discovery evidence only: CLIENT_DISCOVERY and CLIENT_PRINT stay
NOT_TESTED.

Environment:
  AVAHI_SERVICE_NAME      Published service name (default: OneCloud Printer)
  AVAHI_SERVICE_TYPE      DNS-SD type (default: _ipp._tcp)
  AVAHI_BROWSE_TIMEOUT    Browser timeout in seconds (default: 3)
USAGE
}

SERVICE_NAME="${AVAHI_SERVICE_NAME:-OneCloud Printer}"
SERVICE_TYPE="${AVAHI_SERVICE_TYPE:-_ipp._tcp}"
BROWSE_TIMEOUT="${AVAHI_BROWSE_TIMEOUT:-3}"

while (($# > 0)); do
    case "$1" in
        --name)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            SERVICE_NAME="$2"
            shift 2
            ;;
        --type)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            SERVICE_TYPE="$2"
            shift 2
            ;;
        --timeout)
            if (($# < 2)); then
                usage >&2
                exit 64
            fi
            BROWSE_TIMEOUT="$2"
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

if [[ -z "$SERVICE_NAME" ]]; then
    printf 'Service name must not be empty\n' >&2
    exit 64
fi
if [[ ! "$SERVICE_TYPE" =~ ^_[A-Za-z0-9-]+\._(tcp|udp)$ ]]; then
    printf 'Invalid DNS-SD service type: %s\n' "$SERVICE_TYPE" >&2
    exit 64
fi
if [[ ! "$BROWSE_TIMEOUT" =~ ^[0-9]+$ ]]; then
    printf 'Invalid browse timeout: %s\n' "$BROWSE_TIMEOUT" >&2
    exit 64
fi
timeout_seconds=$((10#$BROWSE_TIMEOUT))
if ((timeout_seconds < 1 || timeout_seconds > 60)); then
    printf 'Browse timeout must be between 1 and 60 seconds\n' >&2
    exit 64
fi

publication_status=NOT_TESTED

if ! command -v avahi-browse >/dev/null 2>&1; then
    publication_status=NOT_TESTED
elif command -v timeout >/dev/null 2>&1; then
    browse_rc=0
    browse_output="$(timeout "$timeout_seconds" avahi-browse -rt "$SERVICE_TYPE" 2>/dev/null)" || browse_rc=$?
    if ((browse_rc == 0)) && grep -Fq -- "$SERVICE_NAME" <<<"$browse_output"; then
        publication_status=DETECTED
    else
        publication_status=FAIL
    fi
else
    browse_rc=0
    browse_output="$(avahi-browse -rt "$SERVICE_TYPE" 2>/dev/null)" || browse_rc=$?
    if ((browse_rc == 0)) && grep -Fq -- "$SERVICE_NAME" <<<"$browse_output"; then
        publication_status=DETECTED
    else
        publication_status=FAIL
    fi
fi

printf 'AVAHI_SERVICE_NAME=%s\n' "$SERVICE_NAME"
printf 'AVAHI_SERVICE_TYPE=%s\n' "$SERVICE_TYPE"
printf 'SERVICE_PUBLICATION=%s\n' "$publication_status"
printf 'CLIENT_DISCOVERY=NOT_TESTED\n'
printf 'CLIENT_PRINT=NOT_TESTED\n'
printf 'NOTE=Avahi publication is discovery evidence, not client discovery or print success\n'

if [[ "$publication_status" == DETECTED ]]; then
    exit 0
fi
if [[ "$publication_status" == FAIL ]]; then
    exit 1
fi
exit 2