#!/usr/bin/env bash
# Check the discovery and job-format prerequisites without submitting a job.
set -uo pipefail

usage() {
    printf 'Usage: %s LAN_IPV4 CUPS_QUEUE [IPP_PORT]\n' "${0##*/}"
}

if [[ ${1:-} == --help ]]; then usage; exit 0; fi
host=${1:-}
queue=${2:-}
port=${3:-631}
if (( $# < 2 || $# > 3 )) || [[ ! $host =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ||
    ! $queue =~ ^[A-Za-z0-9._-]+$ || $queue == . || $queue == .. ||
    ! $port =~ ^[1-9][0-9]{0,4}$ ]] || (( port > 65535 )); then
    usage >&2
    exit 64
fi
IFS=. read -r -a octets <<< "$host"
for octet in "${octets[@]}"; do
    if [[ ! $octet =~ ^(0|[1-9][0-9]{0,2})$ ]] || (( octet > 255 )); then
        usage >&2
        exit 64
    fi
done

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ipp=NOT_TESTED
airprint=NOT_TESTED
mopria=NOT_TESTED

# In parsable mode Avahi escapes semicolons in instance names. Leave the
# remaining fields in txt so separators inside TXT values are preserved.
probe_dns_sd() {
    local service=$1 format=$2 capability=$3 output event address srv_port txt
    local pdl_pattern='"pdl=([^" ]+)"' capability_pattern="\"${capability}=[^\" ]+\""
    output=$(timeout --kill-after=1s 8s avahi-browse -rpt "$service") || return 1
    while IFS=';' read -r event _ _ _ _ _ _ address srv_port txt; do
        [[ $event == '=' && $address == "$host" && $srv_port == "$port" ]] || continue
        [[ $txt == *"\"rp=printers/$queue\""* && $txt =~ $capability_pattern && $txt =~ $pdl_pattern ]] || continue
        [[ ,${BASH_REMATCH[1]}, == *",$format,"* ]] && return 0
    done <<< "$output"
    return 1
}

if command -v timeout >/dev/null 2>&1; then
    if command -v ipptool >/dev/null 2>&1; then
        ipp=FAIL
        if timeout --kill-after=1s 15s ipptool -q -T 4 -V 2.0 \
            "ipp://$host:$port/printers/$queue" "$script_dir/mobile-print.test"; then
            ipp=DETECTED
        fi
    fi
    if command -v avahi-browse >/dev/null 2>&1; then
        airprint=FAIL
        probe_dns_sd _universal._sub._ipp._tcp image/urf URF && airprint=DETECTED
        mopria=FAIL
        probe_dns_sd _ipp._tcp image/pwg-raster mopria-certified && mopria=DETECTED
    fi
fi

printf 'MOBILE_IPP=%s\nAIRPRINT_DNS_SD=%s\nMOPRIA_DNS_SD=%s\n' "$ipp" "$airprint" "$mopria"
printf 'AIRPRINT_CLIENT_DISCOVERY=NOT_TESTED\nAIRPRINT_PRINT=NOT_TESTED\nMOPRIA_CLIENT_DISCOVERY=NOT_TESTED\nMOPRIA_PRINT=NOT_TESTED\n'
case " $ipp $airprint $mopria " in
    *' FAIL '*) exit 1 ;;
    *' NOT_TESTED '*) exit 2 ;;
esac
