# Phase 3: Network Printing

On December 5, 2026, the OneCloud served a real Samsung SCX-4521F queue over
LAN IPP. Deployment used Debian Bookworm's CUPS and Avahi, the armhf SpliX
package, and the USB URI reported by the device through CUPS. The queue is
`onecloud-scx4521f`. The scripts below remain read-only.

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

## Verified deployment and remaining checks

- The queue uses `drv:///splix-samsung.drv/scx4521f.ppd` with the `rastertoqpdl`
  filter. CUPS listens on the device's current LAN IPv4 address and loopback.
  The LAN interface is `eth0`. Web administration requires HTTPS and a CUPS system administrator. The address
  is leased by DHCP, so it must stay stable for the address-specific listener.
- CUPS advertises its live shared queue via Avahi on `eth0` over IPv4. The
  `_ipp._tcp` and `_universal._sub._ipp._tcp` records were observed. The live
  queue supplies the TXT fields. The repository's template was left unused.
- A Windows client received a printer mDNS response and, via native `curl.exe`,
  queried the queue and submitted IPP job 2. A WSL Ubuntu client queried the
  queue and submitted job 3 via IPP. The server returned `completed` and one
  impression for both jobs. The user confirmed that both pages printed, along with the local USB test page.
- Windows `Add-Printer` returned `0x80070005` in the available non-elevated
  session. Native Windows queue setup and native Linux CUPS queue setup remain
  unverified. Android Mopria and iOS/macOS AirPrint require their own clients
  to discover the queue and print a page.

The on-device checks used the real queue and service names:

```sh
CUPS_QUEUE=onecloud-scx4521f ./src/network/ipp-status.sh
AVAHI_SERVICE_NAME='OneCloud Samsung SCX-4521F' ./src/network/avahi-status.sh
```

For a manual IPP client, use
`ipp://<onecloud-lan-ip>:631/printers/onecloud-scx4521f`. Keep the LAN address
and USB serial in local deployment records. See the
[acceptance checklist](acceptance-checklist.md#phase-3-network-printing) for
verification status.

## Edit the display name in CUPS

Open `https://<onecloud-lan-ip>:631/printers/onecloud-scx4521f` from the
same LAN. Select **Administration → Modify Printer**, sign in as a CUPS
system administrator, and edit **Description**. Keep the current USB device,
sharing setting, and driver while completing the remaining steps. The IPP
queue URI continues to use `onecloud-scx4521f`.
