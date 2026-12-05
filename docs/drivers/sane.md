# SANE scan research

Status: **research only**. No OneCloud scan has been run for this slice.

## Backend position

- Primary research backend: xerox_mfp.
- Samsung historical driver: a separate candidate requiring its own license,
  target/toolchain, device access, and real-hardware investigation.
- No standalone samsung SANE backend is asserted without evidence.
- The SANE xerox_mfp description lists Samsung SCX-4x21 at USB 04e8:3419
  with status **untested** (backend version 1.0-13). The local SCX-4521F
  remains unverified until enumerated and scanned on hardware.

Upstream reference:
<https://gitlab.com/sane-project/backends/-/raw/master/doc/descriptions/xerox_mfp.desc>

## Five independent checks

| Level | Check | Success evidence | What it does not prove |
|---|---|---|---|
| 1 | USB identification | Target VID/PID appears in sysfs or lsusb | SANE support or scan success |
| 2 | Low-level USB probe | sane-find-scanner reports a scanner | Backend support or scan success |
| 3 | SANE enumeration | scanimage -L prints a device line | Data can actually be acquired |
| 4 | Flatbed scan | Explicit bounded scanimage run creates a readable image | ADF works |
| 5 | ADF scan | Explicit bounded batch scan produces expected pages in order | Flatbed or network client works |

src/scan/usb-detect.sh checks level 1. src/scan/sane-detect.sh keeps levels
1-3 separate and always reports levels 4-5 as NOT_TESTED.
scan-flat.sh and scan-adf.sh are separate, confirmation-gated tools and are
never invoked by detection.

## Guarded scan tools

Both scan tools require an explicit --confirm, the corresponding enable
setting (AUTO_SCAN_TEST=1 or AUTO_ADF_TEST=1), an installed scanimage, and a
bounded SCAN_TIMEOUT. Defaults are safe: no scan or paper feed. A missing
confirmation or disabled setting returns SKIPPED. The tools do not install
packages, discover a device, or claim network-scan success.

ADF additionally requires an operator to load paper and inspect page count,
order, and completeness. A successful flatbed scan does not prove ADF works.

## Real-hardware acceptance sequence

1. Run USB detection and record USB_DETECTION.
2. Run sane-find-scanner and record its independent state.
3. Run scanimage -L and record enumeration separately.
4. Only after explicit authorization, run a bounded flatbed scan and inspect
   the output image.
5. Only after a separate explicit authorization, run a bounded ADF scan with
   paper loaded and inspect every page.
6. Record failures without promoting DETECTED to PASS.

## Dependencies and licensing

SANE packages and xerox_mfp are third-party components under their own
licenses (GPL-2.0 with possible backend exceptions). No third-party code is
bundled here. Do not relabel third-party code as MIT. Confirm the exact Debian
package version and license before redistribution.

## Pending verification

- Target OneCloud toolchain/target architecture build and package selection.
- Whether 04e8:3419 is actually exposed by the real printer.
- Whether xerox_mfp enumerates and scans the real SCX-4521F.
- Flatbed and ADF behavior, page count, quality, and failures.
- Whether the historical Samsung path is legally and technically usable.
