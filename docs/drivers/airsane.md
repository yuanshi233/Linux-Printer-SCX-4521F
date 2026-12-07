# AirSane network scan research

## OneCloud results on 2026-12-07

AirSane v0.4.16 was built natively with CMake from the pinned upstream release. The binary was checked as ELF 32-bit ARM EABI5, hard-float. A bounded temporary systemd unit verified exposure and acquisition before deployment. The installed `airsaned.service` runs under `saned`, binds `eth0`, uses a client allowlist and has the web interface disabled.

| Layer | Result |
|---|---|
| DNS-SD | Avahi resolved `_uscan._tcp` on eth0 IPv4. Windows independently received the PTR. |
| eSCL capabilities | A Windows LAN client received HTTP 200 and XML advertising Platen, ADF, and PNG, JPEG and PDF output. |
| eSCL image acquisition | The system Bookworm backend returned HTTP 503 at `NextDocument`. With the isolated backend, `ScanJobs` returned HTTP 201 and `NextDocument` returned HTTP 200. A Windows client saved and validated the 852 × 1156 grayscale PNG twice, including once after service installation. |
| SANE network fallback | `saned` and the net backend enumerated the USB scanner through loopback in an isolated network namespace. Scan acquisition remains incomplete. |
| Native clients | Native Windows scanning, Apple AirScan, Linux sane-airscan, and Android Mopria Scan remain `NOT_TESTED`. |

## Deployed settings

The independently installed runtime is in `/opt/onecloud-scan` and its configuration is in `/etc/airsane/onecloud`. `airsaned.service` uses `SANE_CONFIG_DIR` and `LD_LIBRARY_PATH` to select these files. The project installer and uninstaller leave this independently installed service alone. The [systemd reference](../../config/airsaned.service) records the enabled unit. Provide a nonempty allowlist in `access.conf` with one `allow <trusted-client-ip>` line per trusted client. Keep the file readable by `saned` and replace `eth0` if using a different LAN interface.

For local checks with the isolated runtime, keep the shared scanner idle:

```sh
SANE_CONFIG_DIR=/etc/airsane/onecloud \
LD_LIBRARY_PATH=/opt/onecloud-scan/lib:/opt/onecloud-scan/lib/sane \
/opt/onecloud-scan/bin/scanimage -L
```

The first scanner is available through `http://<onecloud-lan-ip>:8090/eSCL`. Verify the access list before adding another client. A successful `_uscan._tcp` query or capability response is discovery evidence. A validated image from `NextDocument` is scan evidence. After a software reboot, the service and scanner-readiness probe recovered automatically and a Windows client saved another validated 852 × 1156 PNG. A full power-loss restart with the new scanner runtime and native client apps remain separate checks.

## Build and recovery notes

Use the [AirSane v0.4.16 source release](https://github.com/SimulPiscator/AirSane/releases/tag/v0.4.16) and Debian signed source indexes for `sane-backends 1.3.1-3`. On Bookworm armhf, the native AirSane build used CMake and the SANE, Avahi, JPEG and PNG development packages. The isolated scan runtime used libusb and the native Autotools toolchain. In the extracted Debian source tree, the validated core build was:

```sh
autoreconf -fi
BACKENDS=xerox_mfp ./configure --prefix=/opt/onecloud-sane \
  --disable-doc --disable-locking --without-snmp --without-v4l --without-gphoto2
make -j2
make install DESTDIR="$staging"
```

Copy the staged `lib` and `bin/scanimage` into the separate runtime location above, and place the AirSane binary in its `bin` directory. Keep the Bookworm system libraries in place. Store `xerox_mfp` in the runtime's `dll.conf` and use the scanner-specific `xerox_mfp.conf`. The OneCloud readiness service can select the same frontend with a systemd drop-in that sets `PATH`, `SANE_CONFIG_DIR`, and `LD_LIBRARY_PATH`. If removing the separate runtime, disable `airsaned.service` and remove that local readiness drop-in before removing the runtime files. Keep logs, reports and backups available for diagnosis.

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
| SANE frontend | Uses local SANE devices | Local scanner enumerated. Image acquisition failed. |
| AirScan/eSCL server | Serves AirScan/eSCL clients | Capabilities and job creation verified. Image acquisition failed. |
| mDNS publication | Advertises scanners via mDNS | `_uscan._tcp` published over test LAN |
| Apple clients | Image Capture/Preview should discover it | NOT_TESTED |
| Windows eSCL | Windows 10/11 clients | Direct HTTP tested. Native client `NOT_TESTED`. |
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
