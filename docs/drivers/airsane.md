# AirSane network scan research

Status: **research only; not installed, built, or scanned on OneCloud.**

## Position

AirSane is the priority research path for network scanning. It is a SANE
frontend and scanner server that publishes locally available SANE devices via
mDNS and serves AirScan/eSCL clients. It **depends on a working local SANE
device**; AirSane cannot make an unsupported or undetected scanner work.

saned remains the alternate network-scan path. It exposes SANE over the
network but does not provide AirSane's AirScan/eSCL server behavior.

Upstream references:

- AirSane: <https://github.com/SimulPiscator/AirSane>
- AirSane README: <https://raw.githubusercontent.com/SimulPiscator/AirSane/master/README.md>

## Protocol and discovery layers

| Layer | What AirSane/upstream claims | Local status |
|---|---|---|
| SANE frontend | Uses local SANE devices | NOT_TESTED on OneCloud |
| AirScan/eSCL server | Serves AirScan/eSCL clients | NOT_TESTED |
| mDNS publication | Advertises scanners via mDNS | NOT_TESTED |
| Apple clients | Image Capture/Preview should discover it | NOT_TESTED |
| Windows eSCL | Windows 10/11 clients | NOT_TESTED |
| Android Mopria Scan | Upstream README says Mopria Scan detects AirSane since 1.4.10 | PENDING |
| Linux sane-airscan | Can enumerate AirSane through the airscan backend | NOT_TESTED |

Protocol/discovery evidence is not a scan success. HTTP reachability and mDNS
publication are likewise not client discovery or a completed scan.

## Dependency on local SANE

    USB device -> local SANE backend -> scanimage enumeration -> local scan
               -> AirSane -> mDNS/eSCL -> client discovery -> client scan

Every arrow is a separate acceptance boundary. If the local SANE device does
not enumerate or scan, AirSane has nothing usable to publish. Do not install
the Avahi template while the local device is unverified.

## Configuration templates

- config/avahi/onecloud-scan.service.xml is a placeholder-only _uscan._tcp
  discovery record. Replace all placeholders and test with a unique service
  name on the target LAN.
- config/saned/saned.conf is a least-privilege access template. It contains
  no private LAN address and must be merged with existing system entries.

AirSane is GPL-3.0. Do not relabel it as MIT or redistribute a combined build
without a license and distribution review. Record source revision, checksums,
build commands, target triple, and resulting binary linkage before adoption.

## Build and dependency questions

- Confirm the target toolchain from Phase 1 output; do not hardcode a target.
- Confirm required libsane, JPEG, PNG, Avahi, and USB development packages for
  the actual target distribution.
- Confirm AirSane builds under the detected target and runs as the SANE user.
- Confirm it can see the same device as sudo -u saned scanimage -L.
- Confirm mDNS is visible on the target LAN without publishing private data.
- Confirm eSCL/AirScan client discovery and actual client scan separately.
- Confirm Mopria Scan compatibility on a real Android device; do not infer it
  from upstream README text alone.
- Keep saned as the fallback and test it independently.

## Real-hardware acceptance sequence

1. Verify a local SANE scanner enumerates and scans.
2. Build AirSane for the detected target without installing packages here.
3. Start it and verify only its local HTTP/status surface.
4. Verify mDNS/eSCL publication.
5. Verify a real client discovers the scanner.
6. Verify that client completes a scan and retrieves the output.
7. Repeat separately for flatbed and ADF if exposing both.
8. Record Mopria as pending until tested on Android.

## Pending work

- No AirSane binary or source is present in this repository.
- No OneCloud system changes, package installation, Avahi publication, or
  network scan has been performed.
- eSCL, AirScan, mDNS, and Mopria compatibility remain unverified on hardware.
