# OneCloud Printer — Acceptance Checklist

The phase tables aggregate evidence from separate runs. The initial host survey was recorded at `b3714c0` on 2026-12-05. Later checks that day recorded printer USB identification (`04e8:3419`, completing Phase 0), deployment and printing. On-device scan evidence was recorded on 2026-12-07. The Phase 4–5 scan results are not part of the initial snapshot.

## Diagnostic State Machine

| State | Definition |
|---|---|
| NOT_TESTED | Detection not yet executed |
| DETECTED | Device/component detected (NOT equal to PASS) |
| PASS | On-device detection passed |
| FAIL | On-device detection failed |
| SKIPPED | Skipped by configuration or unmet prerequisite |
| SIMULATED | Passed in simulated environment only (NOT equal to on-device PASS) |
| INCOMPLETE | Detection or report write incomplete |

Each item records its state independently. USB identification, SANE enumeration, actual scanning and ADF operation each require their own evidence. IPP `completed` and `job-impressions-completed` establish the CUPS job result. Physical print acceptance requires observed paper output.

## Evidence Levels

Record the tested revision or working-tree snapshot, environment and result for each check.

| Level | Required evidence | Current evidence |
|---|---|---|
| IMPLEMENTED | The required code, tests or documentation exist. | Phase 1 foundation tooling, tests and bilingual documentation. |
| SYNTAX_CHECKED | The shell scripts pass `bash -n` on the tested snapshot. | 2026-12-05 local run: `bash -n` passed for all 30 scripts. |
| OFFLINE_TESTED | The automated fixture and mock tests pass, with root-only cases tracked separately. | 2026-12-05 local run: all seven suites passed, including services and the separate UID 0 configuration run. |
| SIMULATED_INSTALL | Temporary-root install, installed entry points, uninstall, backup verification and restore pass. | 2026-12-05 local run: the install lifecycle suite and the standalone backup verification and restore check passed. |
| ONECLOUD_DEVICE_TESTED | The named functional check passes on the OneCloud and its output is retained. | Live deployment, service startup, configuration and report I/O, udev rule matching, and the SpliX native build verified. |
| PRINTER_HARDWARE_TESTED | The named hardware operation passes on the SCX-4521F and its output is retained. | USB identity confirmed and the user confirmed physical output from the local USB queue. The separate SANE runtime produced a valid local flatbed PNG and two validated local ADF pages. |
| CLIENT_PRINT_TESTED | A real client submits a job and physical output is observed. | The user confirmed physical output from the Windows curl and WSL Ubuntu direct IPP jobs. |
| CLIENT_SCAN_TESTED | A real client completes a scan. | Windows direct eSCL returned a validated flatbed PNG. Native apps and network ADF remain `NOT_TESTED`. |

[Bash CI](../.github/workflows/bash-ci.yml) checks script syntax and ShellCheck, runs the offline suite and reruns `test/test_common.sh` as UID 0. It checks simulated install and uninstall, manifest verification, verify-only behavior and restore of modified contents. It also verifies the systemd units and udev rules, parses XML and workflow YAML, and checks tracked Markdown for inline local links, common disclosure patterns, and device-summary totals.

The 2026-12-05 local checks used a pre-commit working-tree snapshot. ShellCheck passed for all 30 scripts. systemd unit verification, udev rule verification, XML parsing and YAML parsing also passed. No hosted result is recorded for that uncommitted snapshot.

The 2026-12-20 engineering-review fix was checked locally in WSL Ubuntu: `bash -n` and `shellcheck --severity=warning` passed on 32 scripts, all seven fixture suites passed, the UID 0 configuration run and standalone backup/restore check passed, and the systemd, udev, XML, YAML and documentation checks passed. The hosted CI and device/client results for the repair are not recorded.

Hosted evidence for committed revisions: on 2026-12-07, [Bash CI](https://github.com/yuanshi233/Linux-Printer-SCX-4521F/actions/runs/47795104171) reported success for `0269ff7`; on 2026-12-20, [Bash CI](https://github.com/yuanshi233/Linux-Printer-SCX-4521F/actions/runs/50615416319) and [CodeQL Advanced](https://github.com/yuanshi233/Linux-Printer-SCX-4521F/actions/runs/50615416351) reported success for `d2b17bf`. CodeQL analyzed GitHub Actions, not Bash. These runs do not validate later working-tree changes, OneCloud or printer hardware, or real clients.

## Phase 0: Environment Survey

| # | Item | Status | Notes |
|---|---|---|---|
| 0.1 | CPU architecture confirmed (armhf) | DETECTED | Dual-core Cortex-A5 |
| 0.2 | Memory confirmed (981 MiB) | DETECTED | |
| 0.3 | Storage confirmed (6.9 GB eMMC, 5.5 GB avail) | DETECTED | |
| 0.4 | USB controller confirmed (2x dwc2) | DETECTED | |
| 0.5 | Armbian version confirmed (25.11.0-trunk bookworm) | DETECTED | |
| 0.6 | Kernel version confirmed (6.12.43-current-meson) | DETECTED | |
| 0.7 | Network interface confirmed (eth0 UP) | DETECTED | |
| 0.8 | USB printer identified (04e8:3419) | DETECTED | SCX-4x21 Series. Phase 0 is `COMPLETED`. |

## Phase 1: Project Foundation

| # | Item | Status | Notes |
|---|---|---|---|
| 1.1 | Directory structure exists | PASS | Live deployment verified |
| 1.1a | Build environment detection output recorded | PASS | `armhf`, `arm-linux-gnueabihf`, 32-bit |
| 1.2 | systemd unit verification and startup on OneCloud | PASS | `systemd-analyze verify` passed. Diagnose and printer units started successfully. |
| 1.2a | Sandboxed printer, scan and diagnose units on OneCloud | NOT_TESTED | Verify all three units start under the hardened settings and can write in their allowed log and state directories. Static unit verification and simulated services do not exercise the device sandbox. |
| 1.3 | udev rule matches the real USB device | PASS | `udevadm info` showed the expected `SYSTEMD_WANTS` |
| 1.4 | Deployed configuration read and write | PASS | Verified on OneCloud |
| 1.5 | Report read and write | PASS | Verified on OneCloud |
| 1.5a | Log directory writable | NOT_TESTED | Report I/O verified separately |
| 1.6 | Live installation | PASS | Live deployment completed |
| 1.6a | One-click install in a clean environment | NOT_TESTED | Temporary-root install is covered by `test/test_install.sh` |
| 1.7 | Installed diagnostic loads installed common library | NOT_TESTED | Covered by the offline installed-entry-point test |
| 1.8 | Single config path is read by installed diagnostic | NOT_TESTED | Exact path selection is covered by the offline installed-entry-point test |
| 1.9 | Physical USB hotplug triggers the unit | NOT_TESTED | |
| 1.10 | Service startup after a power cycle | PASS | Both startup units succeeded. This boot generated a fresh report with USB `DETECTED`. LAN IPP returned `successful-ok`, Avahi published the queue, and HTTPS administration issued a login challenge. No post-reboot print job was submitted. |

## Phase 2: Print Driver

| # | Item | Status | Notes |
|---|---|---|---|
| 2.1 | USB confirms 04e8:3419 | PASS | SCX-4x21 Series |
| 2.2 | SpliX compiles natively on armhf | PASS | SpliX `2.0.0+svn315-7` from a signed Debian source index built `rastertoqpdl` and `pstoqpdl`. `file` identified both as ELF 32-bit ARM EABI5 hard-float. The tested queue continued to use the installed Debian package. |
| 2.3 | PPD configured | PASS | Exact SCX-4521F PPD from Debian armhf SpliX `2.0.0+svn315-7` |
| 2.4 | CUPS queue created | PASS | `onecloud-scx4521f` uses real USB hardware |
| 2.5 | CUPS service starts | PASS | `2.4.2-3+deb12u11` |
| 2.6 | Physical test page observed | PASS | The user confirmed paper output from local USB job #1. IPP recorded one impression. |

## Phase 3: Network Printing

Avahi `0.8-10+deb12u1` is limited to `eth0` and IPv4. CUPS `2.4.2-3+deb12u11` listens on LAN IPv4 and loopback. Web administration is limited to the local interface and requires HTTPS with a CUPS system administrator. Checks returned HTTP `426` over plain HTTP, `401` over HTTPS without credentials, and `200` after administrator authentication. IPP queue access still returned `successful-ok`.

| # | Item | Status | Notes |
|---|---|---|---|
| 3.1 | Avahi service running and DNS-SD publication | PASS | `_ipp._tcp` and `_universal._sub._ipp._tcp` verified on `eth0` IPv4 |
| 3.2 | IPP endpoint responds over LAN | PASS | Direct IPP queries from Windows native curl and WSL Ubuntu succeeded |
| 3.3 | Windows system IPP queue setup | FAIL | Queue addition returned `0x80070005` |
| 3.4 | Physical print from the Windows system queue | NOT_TESTED | System queue setup failed |
| 3.5 | Android (Mopria) client discovers printer | NOT_TESTED | |
| 3.6 | Android (Mopria) physical print | NOT_TESTED | |
| 3.7 | iOS/macOS (AirPrint) client discovers printer | NOT_TESTED | |
| 3.8 | iOS/macOS (AirPrint) physical print | NOT_TESTED | |
| 3.9 | Linux client connects to the IPP endpoint | PASS | WSL Ubuntu queried the queue over LAN |
| 3.10 | WSL Ubuntu direct IPP physical print | PASS | The user confirmed paper output from job #3. Native Linux CUPS queue setup remains `NOT_TESTED`. |
| 3.11 | Windows client receives DNS-SD PTR | PASS | Independently received the mDNS PTR |
| 3.12 | Windows native curl IPP job completes and prints | PASS | IPP recorded one impression for job #2. The user confirmed paper output. |
| 3.13 | WSL Ubuntu IPP job completes over LAN | PASS | Job #3 reached IPP `completed` with `job-impressions-completed=1`. See 3.10 for paper output. |
| 3.14 | Mobile DNS-SD advertisement from a LAN host | DETECTED | Live PTR, SRV and TXT for IPP, IPPS and the AirPrint universal subtype. The TXT record advertised URF, PWG Raster and the CUPS Mopria marker. |
| 3.15 | Mobile IPP formats and `Validate-Job` | PASS | OneCloud returned `successful-ok` for the attribute query and for URF, PWG Raster and PDF. No job was submitted. |

### Offline mobile protocol simulation

**SIMULATED** — Linux loopback with real `ipptool` and fixture DNS-SD output. The production probe verified queue attributes and `Validate-Job` for URF, PWG Raster and PDF, reported failure when the fixture refused either raster format or stopped accepting jobs. No job or document was sent. No phones were used; rows 3.5–3.8 remain `NOT_TESTED`. Reproduce with [the simulation commands](network-printing.md#simulate-mobile-printing-without-a-phone). This result is separate from the device acceptance totals.

## Phase 4: Scan Driver

| # | Item | Status | Notes |
|---|---|---|---|
| 4.1 | SANE installed | PASS | Debian Bookworm `sane-utils` and `libsane1` 1.2.1-2 on armhf, 2026-12-07. |
| 4.2 | sane-find-scanner identifies scanner | DETECTED | Samsung `04e8:3419` / SCX-4x21 Series. |
| 4.3 | SANE enumerates the device | DETECTED | `xerox_mfp` reported SAMSUNG/ORION after a manual USB reset. Initial device inquiry had timed out. Device options list `Flatbed`, `ADF`, and `Auto`. |
| 4.4 | Flatbed image acquisition | PASS | The Bookworm backend timed out at `RESERVE_UNIT`. With an isolated build from Debian source `1.3.1-3`, the explicit flatbed scan produced a validated 852 × 1156 grayscale PNG. |
| 4.5 | Local ADF multi-page scan succeeds | PASS | The operator loaded two sheets. Explicit `--source=ADF` and `--batch-count=2` produced two validated 1284 × 2075 grayscale PNGs. |

## Phase 5: Network Scanning

| # | Item | Status | Notes |
|---|---|---|---|
| 5.1 | AirSane compiles on armhf | PASS | Upstream v0.4.16 built with CMake on OneCloud. `file` confirmed ARM EABI5 hard-float. |
| 5.2 | AirSane service starts | PASS | `airsaned.service` is enabled and active. It runs as `saned`, uses the isolated runtime, and admits allowlisted clients on the LAN. After a software reboot, the service became active automatically and a new Windows eSCL job returned a valid PNG. |
| 5.3 | mDNS declares scan service | DETECTED | `_uscan._tcp` resolved through Avahi on eth0 IPv4. A Windows client received the PTR independently. |
| 5.4 | Client reads eSCL scanner capabilities | PASS | Independent Windows HTTP client read `ScannerCapabilities` and saw Platen, ADF and PNG support. Native client discovery remains `NOT_TESTED`. |
| 5.5 | Client acquires an eSCL scan | PASS | With the isolated backend, Windows received HTTP 201 from `ScanJobs`, HTTP 200 from `NextDocument`, and a valid 852 × 1156 PNG. Repeated after live service installation. |
| 5.6 | saned alternative path enumerates scanner | DETECTED | The SANE net backend listed the scanner through loopback in an isolated network namespace. Remote scan output remains unverified. |
| 5.7 | Multi-page PDF merge succeeds | PASS | The two real ADF images were embedded as separate pages and merged with `pdf-merge.sh`. `pdfinfo` found two pages and `pdfimages` verified each page image against its corresponding input. |

## Phase 6: On-Site Automated Acceptance

| # | Item | Status | Notes |
|---|---|---|---|
| 6.1 | OneCloud auto-starts | PASS | Automatic startup observed after the power cycle recorded on 2026-12-05. |
| 6.2 | Detection completes without SSH | PASS | Boot journal and matching current-boot report show automatic diagnostic service completion. |
| 6.3 | USB printer identified | DETECTED | Current-boot diagnostic reported `04e8:3419`. |
| 6.4 | Report persisted to /var/lib/onecloud-printer/reports/ | PASS | Full JSON reports and status were read from persistent storage. |
| 6.5 | Complete reports retained across boots | PASS | Five complete reports from three boots were present before the final test. The Phase 4–7 report SHA-256 was unchanged after a subsequent software reboot. |
| 6.6 | Report marked INCOMPLETE if write interrupted | SIMULATED | OneCloud recovered an injected partial write in an isolated report directory and preserved the preceding complete report byte-for-byte. |
| 6.7 | Hardware detection without a network connection | SIMULATED | With `unshare -n` on OneCloud, the installed diagnostic still reported USB `DETECTED`. Physical Ethernet-disconnected boot remains `NOT_TESTED`. |
| 6.8 | Automatic print disabled at boot | PASS | Boot report recorded `AUTO_PRINT_TEST=0` and the printer service ran its USB and CUPS probes. |
| 6.9 | Automatic scan disabled at boot | PASS | Boot report recorded `AUTO_SCAN_TEST=0` and scanner startup only runs enumeration. |
| 6.10 | Automatic ADF feed disabled at boot | PASS | Boot report recorded `AUTO_ADF_TEST=0` and the diagnostic and scanner service have no ADF acquisition step. |

## Phase 7: Final Delivery

| # | Item | Status | Notes |
|---|---|---|---|
| 7.1 | Project installation and upgrade | PASS | Candidate passed the temporary-root lifecycle tests on OneCloud. The live upgrade preserved the configuration and the print and scan services. A clean live reinstall remains unverified. |
| 7.2 | One-click uninstall passes in temporary root | SIMULATED | Lifecycle test verifies the removal of project-owned files. |
| 7.3 | Uninstall preserves system CUPS/SANE/Avahi | SIMULATED | Fixture configuration content and optional scanner-service settings preserved. |
| 7.4 | Uninstall outputs uninstall and restore report | SIMULATED | Lifecycle suite verifies reports and backup integrity. |
| 7.5 | Autostart enabled | PASS | Installed diagnostic, printer readiness, and scanner readiness units are enabled. The new boot completed the scanner readiness probe and published the AirSane endpoint. |
| 7.6 | Diagnostic report produced on OneCloud | PASS | Report generation succeeds and records independent status for each probe. See Phase 4 for the separate scanner acquisition results. |

### Documentation checks

| # | Item | Status | Notes |
|---|---|---|---|
| 7.7 | Chinese documentation links | VERIFIED | Local relative links and heading anchors checked on 2026-12-05 |
| 7.8 | English documentation links | VERIFIED | Local relative links and heading anchors checked on 2026-12-05 |

---

## Device acceptance summary

Counts include Phase 0–7 device rows only. Documentation checks (`VERIFIED`) and hosted CI runs are separate.

| Status | Count |
|---|---|
| DETECTED | 14 |
| NOT_TESTED | 11 |
| PASS | 40 |
| FAIL | 1 |
| SIMULATED | 5 |

Local USB and direct IPP printing have user-confirmed paper output. Local flatbed and direct Windows eSCL returned valid PNG images with the isolated SANE runtime. A local ADF batch produced two validated images and a two-page PDF in feed order. Client compatibility and remaining physical checks are listed in each phase.
