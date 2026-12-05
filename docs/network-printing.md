# Phase 3: Network Printing

This document covers a read-only network-printing slice. It does not install
CUPS, configure a queue, start Avahi, or submit a print job. Printer USB
identification remains pending until it is observed on the OneCloud.

## Terms and boundaries

| Layer | Role | What it proves |
|---|---|---|
| IPP | HTTP-based printing protocol used by CUPS | A scheduler or queue can be reached; it does not prove a client print |
| Avahi/mDNS/DNS-SD | Local network service discovery | The IPP service is advertised; it does not prove a client can print |
| AirPrint | Apple client compatibility profile built on IPP and Bonjour/DNS-SD | A pending real iOS/macOS test |
| Mopria | Android client compatibility profile using IPP and discovery | A pending real Android test |

CUPS can print locally without Avahi. Avahi supplies discovery only. Starting
CUPS, seeing an IPP port, or seeing an Avahi record is not a client print
success. Keep each acceptance item in its own state.

## Prerequisites

1. A real USB printer or a test environment with a known CUPS queue.
2. A real CUPS queue backed by a valid PPD for Samsung SCX-4521F.
3. Local queue and PPD verified before publishing the Avahi record.
4. Network information supplied as placeholders or local private values; never
   commit private LAN addresses or credentials.
5. Avahi is optional for local CUPS use and required only for the discovery
   test on the target LAN.

The XML in `config/avahi/onecloud-printer.service.xml` is a template. It must
not be installed while `__CUPS_QUEUE__`, `__PRINTER_MODEL__`, or the other
placeholders remain unresolved. The CUPS configuration fragment is also a
review artifact, not a complete replacement for the system `cupsd.conf`.

## Status scripts

`src/network/ipp-status.sh` checks:

- TCP reachability of the CUPS IPP endpoint;
- IPP scheduler reachability through `lpstat -r`;
- existence of the requested queue through `lpstat -p`;
- `CLIENT_PRINT`, which is always `NOT_TESTED` because this script never sends
  a print job.

`src/network/avahi-status.sh` checks only whether the named IPP service is
published through Avahi. It reports `CLIENT_DISCOVERY` and `CLIENT_PRINT` as
`NOT_TESTED`.

Both scripts are observation-only. A missing command produces `NOT_TESTED`;
an attempted check with a negative result produces `FAIL`. `DETECTED` is not
`PASS`.

Example local checks (replace the queue, never use a committed private address):

```sh
CUPS_QUEUE='<queue>' ./src/network/ipp-status.sh
AVAHI_SERVICE_NAME='<published service name>' ./src/network/avahi-status.sh
```

## Acceptance criteria

`src/network/client-acceptance.sh` lists the independent client matrix and is
read-only by default. It never calls a print command. The following are
separate items and must not be inferred from one another:

| Client path | Discovery/connection | Actual print |
|---|---|---|
| Windows | Add the printer by explicit IPP queue URL | One controlled page is printed and collected |
| Android Mopria | Mopria Print Service discovers the service | One controlled document prints through Mopria |
| iOS/macOS AirPrint | AirPrint discovers the service | One controlled document prints through AirPrint |
| Linux | Client CUPS adds the queue by explicit URI or supported discovery | One controlled job prints through the client CUPS setup |

All items start as `NOT_TESTED`. Automatic WSD discovery is not part of this
baseline. A successful local CUPS test, an IPP probe, or an Avahi broadcast
does not satisfy any client-print item.

Actual client testing is a separate, explicit human action on an independent
client. This repository's acceptance script has no execute path: an explicit
`--execute-print` request is refused. Do not run that action as part of
installation or diagnostics.

## Pending real-client tests

- Windows: IPP connection and one physical print.
- Android: Mopria discovery and one physical print.
- iOS/macOS: AirPrint discovery and one physical print.
- Linux: IPP connection and one physical print.

These remain pending until tested against the real Samsung SCX-4521F and the
target OneCloud network. No result in this document may be changed to `PASS`
without evidence from the corresponding client.