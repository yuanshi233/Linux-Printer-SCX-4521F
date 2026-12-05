# OneCloud Printer — Acceptance Checklist

The phase tables track device acceptance. Phase 0 records host inventory; later phases require evidence from the named target. Documentation checks record their own verification status.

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

Each item records its state independently. USB identification, SANE enumeration, actual scanning and ADF operation each require their own evidence. A successful CUPS start or IPP response establishes service readiness. Client printing requires a completed print job.

## Evidence Levels

Record the tested revision or working-tree snapshot, environment and result for each check.

| Level | Required evidence | Current evidence |
|---|---|---|
| IMPLEMENTED | The required code, tests or documentation exist. | Phase 1 foundation tooling, tests and bilingual documentation. |
| SYNTAX_CHECKED | The shell scripts pass `bash -n` on the tested snapshot. | 2026-12-05 local run: `bash -n` passed for all 30 scripts. |
| OFFLINE_TESTED | The automated fixture and mock tests pass, with root-only cases tracked separately. | 2026-12-05 local run: all seven suites passed, including services and the separate UID 0 configuration run. |
| SIMULATED_INSTALL | Temporary-root install, installed entry points, uninstall, backup verification and restore pass. | 2026-12-05 local run: the install lifecycle suite and the standalone backup verification and restore check passed. |
| ONECLOUD_DEVICE_TESTED | The named functional check passes on the OneCloud and its output is retained. | NOT_TESTED |
| PRINTER_HARDWARE_TESTED | The named hardware operation passes on the SCX-4521F and its output is retained. | NOT_TESTED |
| CLIENT_PRINT_TESTED | A real client completes a print job. | NOT_TESTED |
| CLIENT_SCAN_TESTED | A real client completes a scan. | NOT_TESTED |

[Bash CI](../.github/workflows/bash-ci.yml) checks script syntax and ShellCheck, runs the offline suite and reruns `test/test_common.sh` as UID 0. It checks simulated install and uninstall, manifest verification, verify-only behavior and restore of modified contents. It also verifies the systemd units and udev rules and parses XML and workflow YAML.

The 2026-12-05 local checks used a pre-commit working-tree snapshot. ShellCheck passed for all 30 scripts. systemd unit verification, udev rule verification, XML parsing and YAML parsing also passed. The hosted Bash CI result for these changes is `NOT_RUN`. Device and client acceptance require their own runs.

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
| 0.8 | USB printer identified (04e8:3419) | NOT_TESTED | Printer not connected during Phase 0 |

## Phase 1: Project Foundation

| # | Item | Status | Notes |
|---|---|---|---|
| 1.1 | Directory structure exists | NOT_TESTED | IMPLEMENTED; device acceptance not run |
| 1.1a | Build environment detection output recorded | NOT_TESTED | |
| 1.2 | systemd units load on OneCloud | NOT_TESTED | CI checks units with `systemd-analyze verify`; host activation is a separate check |
| 1.3 | udev rule is accepted on OneCloud | NOT_TESTED | CI checks the rule with `udevadm verify`; host hotplug is a separate check |
| 1.4 | Config file templates parse | NOT_TESTED | Offline suite covers config precedence, validation and secure reads |
| 1.5 | Log/report directory writable | NOT_TESTED | |
| 1.6 | One-click install passes | NOT_TESTED | Temporary-root install is covered by `test/test_install.sh` |
| 1.7 | Installed diagnostic loads installed common library | NOT_TESTED | Covered by the installed entry-point test in `test/test_install.sh` |
| 1.8 | Single config path is read by installed diagnostic | NOT_TESTED | Covered by the installed entry-point test in `test/test_install.sh` |

## Phase 2: Print Driver

| # | Item | Status | Notes |
|---|---|---|---|
| 2.1 | USB confirms 04e8:3419 | NOT_TESTED | |
| 2.2 | SpliX compiles on armhf | NOT_TESTED | Untested upstream |
| 2.3 | PPD configured | NOT_TESTED | |
| 2.4 | CUPS queue created | NOT_TESTED | |
| 2.5 | CUPS service starts | NOT_TESTED | Record network printing separately |
| 2.6 | Test page prints | NOT_TESTED | |

## Phase 3: Network Printing

| # | Item | Status | Notes |
|---|---|---|---|
| 3.1 | Avahi service running | NOT_TESTED | |
| 3.2 | IPP endpoint responds | NOT_TESTED | Record the completed client print job separately |
| 3.3 | Windows client discovers printer | NOT_TESTED | |
| 3.4 | Windows client prints successfully | NOT_TESTED | |
| 3.5 | Android (Mopria) client discovers printer | NOT_TESTED | |
| 3.6 | Android (Mopria) client prints successfully | NOT_TESTED | |
| 3.7 | iOS/macOS (AirPrint) client discovers printer | NOT_TESTED | |
| 3.8 | iOS/macOS (AirPrint) client prints successfully | NOT_TESTED | |
| 3.9 | Linux client discovers printer | NOT_TESTED | |
| 3.10 | Linux client prints successfully | NOT_TESTED | |

## Phase 4: Scan Driver

| # | Item | Status | Notes |
|---|---|---|---|
| 4.1 | SANE installed | NOT_TESTED | |
| 4.2 | sane-find-scanner identifies scanner | NOT_TESTED | |
| 4.3 | scanimage -L enumerates device | NOT_TESTED | Record an actual scan separately |
| 4.4 | scanimage actual scan succeeds | NOT_TESTED | |
| 4.5 | ADF multi-page scan succeeds | NOT_TESTED | Record a multi-page ADF scan separately |

## Phase 5: Network Scanning

| # | Item | Status | Notes |
|---|---|---|---|
| 5.1 | AirSane compiles on armhf | NOT_TESTED | |
| 5.2 | AirSane service starts | NOT_TESTED | Record the completed client scan separately |
| 5.3 | mDNS declares scan service | NOT_TESTED | |
| 5.4 | Client discovers scanner via eSCL/AirScan | NOT_TESTED | |
| 5.5 | Client scans successfully via eSCL/AirScan | NOT_TESTED | |
| 5.6 | saned alternative path verified | NOT_TESTED | |
| 5.7 | Multi-page PDF merge succeeds | NOT_TESTED | |

## Phase 6: On-Site Automated Acceptance

| # | Item | Status | Notes |
|---|---|---|---|
| 6.1 | OneCloud auto-starts | NOT_TESTED | |
| 6.2 | Detection completes without SSH | NOT_TESTED | |
| 6.3 | USB printer identified | NOT_TESTED | |
| 6.4 | Report persisted to /var/lib/onecloud-printer/reports/ | NOT_TESTED | |
| 6.5 | Report survives power cycle | NOT_TESTED | |
| 6.6 | Report marked INCOMPLETE if write interrupted | NOT_TESTED | |
| 6.7 | Network unavailable: hardware detection still works | NOT_TESTED | |
| 6.8 | No automatic printing (AUTO_PRINT_TEST=0) | NOT_TESTED | |
| 6.9 | No automatic scanning (AUTO_SCAN_TEST=0) | NOT_TESTED | |
| 6.10 | No automatic ADF feed (AUTO_ADF_TEST=0) | NOT_TESTED | |

## Phase 7: Final Delivery

| # | Item | Status | Notes |
|---|---|---|---|
| 7.1 | One-click install passes | NOT_TESTED | |
| 7.2 | One-click uninstall passes | NOT_TESTED | |
| 7.3 | Uninstall preserves system CUPS/SANE/Avahi | NOT_TESTED | |
| 7.4 | Uninstall outputs uninstall and restore report | NOT_TESTED | |
| 7.5 | Autostart enabled | NOT_TESTED | |
| 7.6 | Full diagnostics pass | NOT_TESTED | |

### Documentation checks

| # | Item | Status | Notes |
|---|---|---|---|
| 7.7 | Chinese documentation links | VERIFIED | Local relative links and heading anchors checked on 2026-12-05 |
| 7.8 | English documentation links | VERIFIED | Local relative links and heading anchors checked on 2026-12-05 |

---

## Device acceptance summary

| Status | Count |
|---|---|
| DETECTED | 7 |
| NOT_TESTED | 54 |
| PASS | 0 |
| FAIL | 0 |

Phase 0 host inventory is the recorded device evidence. Functional OneCloud, SCX-4521F, ADF and real client acceptance remain `NOT_TESTED`.
