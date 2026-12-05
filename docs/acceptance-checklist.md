# OneCloud Printer — Acceptance Checklist

Each item is tracked with one of seven diagnostic states.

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

**Invariants**:
- DETECTED ≠ PASS
- SIMULATED ≠ on-device PASS
- USB identification ≠ scan success
- CUPS startup ≠ client print success

Each item records its state independently.

---

## Phase 0: Environment Survey

| # | Item | Status | Notes |
|---|---|---|---|
| 0.1 | CPU architecture confirmed (armhf) | DETECTED | Dual-core Cortex-A5 |
| 0.2 | Memory confirmed (981 MiB) | DETECTED | |
| 0.3 | Storage confirmed (6.9 GB eMMC, 5.5 GB avail) | DETECTED | |
| 0.4 | USB controller confirmed (2× dwc2) | DETECTED | |
| 0.5 | Armbian version confirmed (25.11.0-trunk bookworm) | DETECTED | |
| 0.6 | Kernel version confirmed (6.12.43-current-meson) | DETECTED | |
| 0.7 | Network interface confirmed (eth0 UP) | DETECTED | |
| 0.8 | USB printer identified (04e8:3419) | NOT_TESTED | Printer not connected during Phase 0 |

## Evidence Levels

| Level | Meaning |
|---|---|
| IMPLEMENTED | Code exists and is syntax-valid |
| OFFLINE_TESTED | Automated offline test passed |
| SIMULATED_INSTALL | Fake-root install/uninstall passed |
| ONECLOUD_DEVICE_TESTED | Executed on the real OneCloud |
| PRINTER_HARDWARE_TESTED | Executed against the real printer |
| CLIENT_PRINT_TESTED | A real client printed successfully |
| CLIENT_SCAN_TESTED | A real client scanned successfully |

## Phase 1: Project Foundation

| # | Item | Status | Notes |
|---|---|---|---|
| 1.1 | Directory structure exists | NOT_TESTED | |
| 1.1a | Build environment detection output recorded | NOT_TESTED | |
| 1.2 | systemd service files parse | NOT_TESTED | |
| 1.3 | udev rules parse | NOT_TESTED | |
| 1.4 | Config file templates parse | NOT_TESTED | |
| 1.5 | Log/report directory writable | NOT_TESTED | |
| 1.6 | One-click install passes | NOT_TESTED | OFFLINE_TESTED + SIMULATED_INSTALL only |
| 1.7 | Installed diagnostic loads installed common library | NOT_TESTED | SIMULATED_INSTALL evidence exists |
| 1.8 | Single config path is read by installed diagnostic | NOT_TESTED | SIMULATED_INSTALL evidence exists |

## Phase 2: Print Driver

| # | Item | Status | Notes |
|---|---|---|---|
| 2.1 | USB confirms 04e8:3419 | NOT_TESTED | |
| 2.2 | SpliX compiles on armhf | NOT_TESTED | Untested upstream |
| 2.3 | PPD configured | NOT_TESTED | |
| 2.4 | CUPS queue created | NOT_TESTED | |
| 2.5 | CUPS service starts | NOT_TESTED | CUPS startup ≠ network print |
| 2.6 | Test page prints | NOT_TESTED | |

## Phase 3: Network Printing

| # | Item | Status | Notes |
|---|---|---|---|
| 3.1 | Avahi service running | NOT_TESTED | |
| 3.2 | IPP endpoint responds | NOT_TESTED | IPP response ≠ client print |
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
| 4.3 | scanimage -L enumerates device | NOT_TESTED | Enumeration ≠ actual scan |
| 4.4 | scanimage actual scan succeeds | NOT_TESTED | |
| 4.5 | ADF multi-page scan succeeds | NOT_TESTED | Actual scan ≠ ADF scan |

## Phase 5: Network Scanning

| # | Item | Status | Notes |
|---|---|---|---|
| 5.1 | AirSane compiles on armhf | NOT_TESTED | |
| 5.2 | AirSane service starts | NOT_TESTED | Service start ≠ client scan |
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
| 7.7 | Chinese doc link check passes | NOT_VERIFIED | |
| 7.8 | English doc link check passes | NOT_VERIFIED | |

---

## Summary

| Status | Count |
|---|---|
| DETECTED | 7 |
| NOT_TESTED | 54 |
| NOT_VERIFIED | 2 |
| PASS | 0 |
| FAIL | 0 |

This checklist is a planning-stage artifact. No functional item has been verified on the real device beyond Phase 0 hardware observation.
