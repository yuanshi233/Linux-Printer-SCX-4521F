# OneCloud Printer — Complete Project Implementation Plan

> Chinese version: [PLAN.zh-CN.md](PLAN.zh-CN.md)

**Project Goal**: Connect Samsung SCX-4521F via USB to Armbian OneCloud and turn it into a fully automated, unattended, LAN print and scan server.

The Phase 1 foundation is implemented. Phase 0 confirmed the OneCloud host inventory. Functional acceptance on OneCloud and the SCX-4521F remains `NOT_TESTED`.

**Architecture Confirmed** (Phase 0 on-device detection): armhf / ARMv7 (32-bit), NOT ARM64.

---

## A. Project Architecture

The OneCloud runs Armbian (Debian 12 Bookworm), connects to Samsung SCX-4521F MFP via USB, and connects to the LAN via eth0.

```
┌─────────────────────────────────────────────┐
│         OneCloud (armhf)                    │
│                                             │
│  ┌──────────┐  ┌──────────┐  ┌───────────┐  │
│  │ printer  │  │   scan   │  │ diagnose  │  │
│  │ service  │  │ service  │  │ service   │  │
│  └────┬─────┘  └────┬─────┘  └─────┬─────┘  │
│       │              │              │        │
│  ┌────┴─────┐  ┌────┴─────┐  ┌─────┴─────┐  │
│  │  CUPS    │  │  SANE    │  │  Report   │  │
│  │ + SpliX  │  │ + AirSane│  │  Generator│  │
│  └────┬─────┘  └────┬─────┘  └───────────┘  │
│       │              │                       │
│       └──────┬───────┘                       │
│         ┌────┴────┐                          │
│         │  USB    │                          │
│         │SCX-4521F│                          │
│         └─────────┘                          │
│                                             │
│  ┌──────────────────────────────────────┐   │
│  │         eth0 (LAN)                   │   │
│  └──────────────────────────────────────┘   │
└─────────────────────────────────────────────┘
```

## B. Technology Choices and Rationale

| Component | Choice | Rationale |
|---|---|---|
| OS | Armbian 25.11 (Debian 12) | Confirmed in Phase 0 |
| Architecture | armhf / ARMv7 | Confirmed by on-device detection |
| Print framework | CUPS | Native Debian package, low memory footprint |
| Print driver | SpliX (preferred candidate) | SCX-4521F listed in support matrix, status Untested |
| Alternative driver | foo2zjs | Independent fallback path |
| Scan framework | SANE | Native Debian package |
| Scan backend | xerox_mfp (primary research) | Most actively discussed MFP backend in community |
| Alternative backend | Samsung historical driver | Separate backup research path |
| Network scan | AirSane (priority research) | eSCL/AirScan/mDNS compatible |
| Alternative network scan | saned | SANE native network daemon |
| Service discovery | Avahi/mDNS | Used for network service discovery and automatic client discovery. Not a prerequisite for basic local CUPS printing. |
| init system | systemd | Native to Armbian |

## C. Print Driver Feasibility Analysis

### SpliX

- SCX-4521F is listed in the SpliX project support matrix
- **Official status: Untested**
- SpliX is positioned as the **preferred candidate driver**, not a verified driver
- Upstream project appears to have ceased active maintenance; recorded as maintenance risk
- Phase 2 must verify: PPD file, cupsFilter dependency, ARMv7 compilation feasibility, GPL-2.0 license compliance
- USB identification and actual printing require on-device verification

### foo2zjs

- Independent alternative research path
- GPL-2.0 license
- Must confirm whether it supports the printer language used by SCX-4521F

### Uncertain Items

- SCX-4521F USB ID 04e8:3419 was NOT verified in Phase 0 (printer not connected)
- SpliX PPD compilation and execution on armhf are untested
- Print quality, speed, and paper handling are all untested

## D. Scan Driver Feasibility Analysis

### SANE xerox_mfp (primary research backend)

- Most actively discussed MFP backend in community
- SCX-4521F 04e8:3419 status in SANE documentation: **Untested**
- Must NOT assert existence of a standalone `samsung` backend without evidence

### Samsung Historical Driver (separate backup research)

- Retained as an independent backup research path
- Requires separate investigation of license and ARMv7 compatibility

### Scan Verification Levels

| Level | What is verified | Status |
|---|---|---|
| 1 | USB detection (lsusb confirms 04e8:3419) | NOT_TESTED |
| 2 | SANE device enumeration (scanimage -L) | NOT_TESTED |
| 3 | Actual scan (scanimage) | NOT_TESTED |
| 4 | ADF scan (scanadf or equivalent) | NOT_TESTED |

**Invariants**:
- USB identification success ≠ scan success
- SANE enumeration success ≠ actual scan success
- Actual scan success ≠ ADF scan success

## E. ARM Compatibility Analysis

- Phase 0 confirmed: armhf / ARMv7 (32-bit), dual-core Cortex-A5
- Toolchain detection is the authoritative source for build-target selection; do not hardcode `armv7hf` from the CPU model
- Phase 1 must record `dpkg --print-architecture`, `dpkg --print-foreign-architectures`, `gcc -dumpmachine`, and `getconf LONG_BIT`; those results determine compiler and linker settings
- Do not assume aarch64 availability
- Memory 981 MiB: CUPS + SANE + Avahi can run, but concurrency must be limited
- Storage 5.5 GB available: sufficient for software installation and log/report retention
- Docker is not used

## F. Unattended Autostart Design

### systemd Service Separation

| Service | Purpose | Independence |
|---|---|---|
| onecloud-printer.service | Print service | Does not depend on scan/diagnose |
| onecloud-scan.service | Scan service | Does not depend on printer/diagnose |
| onecloud-diagnose.service | Diagnostic service | Does not depend on printer/scan |

- Three services do NOT depend on each other for successful startup
- Diagnostic service failure does NOT block printing or scanning
- Any service failure retains logs and status

### udev Hotplug Detection

- Uses udev rules to detect USB device insertion
- USB device delayed connection automatically triggers service startup
- USB wait time defaults to 180 seconds, configurable in config file

### Triggers and Retry Strategy

- All three systemd units use `Restart=no`. Boot triggers the enabled units, and a matching USB hotplug event also triggers the printer and scanner units.
- `StartLimitIntervalSec=300` and `StartLimitBurst=3` bound the start rate.
- The printer and scanner processes retry USB detection with bounded exponential backoff. The wait deadline, attempt limit and backoff intervals are configurable.

### Safety Defaults

| Config | Default | Description |
|---|---|---|
| AUTO_PRINT_TEST | 0 | Prohibit automatic test page printing |
| AUTO_SCAN_TEST | 0 | Prohibit automatic scanning |
| AUTO_ADF_TEST | 0 | Prohibit automatic ADF paper feed |
| USB_WAIT_TIMEOUT | 180 | USB device wait in seconds |

Real printing and scanning are only performed as manually authorized tests.

### Configuration Deployment

The installer validates an existing external configuration and imports it into `/etc/onecloud-printer/onecloud-printer.conf`. It refuses to overwrite a different existing configuration. Runtime callers can override the read path, and secure reads of existing files require Python 3. See [Configuration](../README.md#configuration) for override precedence and how the path is read.

## G. Offline Test Design

### Diagnostic State Machine

Seven states, each explicitly defined:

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

Each detection item records its state independently; states are NOT merged.

### Report Protection Mechanism

- Write flow: `tmp → fsync(file) → rename → fsync(directory)`
- If new report generation fails, the previous complete report is preserved untouched
- Each boot checks whether the previous report is complete
- Incomplete reports are marked `INCOMPLETE` and are NOT rewritten as `PASS`
- Report fields: unique ID (UUID), ISO timestamp, boot_id, software version

### Report Directories

| Path | Purpose |
|---|---|
| /var/log/onecloud-printer/ | Runtime logs (logrotate rotation) |
| /var/lib/onecloud-printer/reports/ | Field test reports |
| /var/lib/onecloud-printer/status.json | Runtime status (atomic write) |
| /var/lib/onecloud-printer/backup/ | Configuration backup |

### Backup and Rollback

- Backup directory: `/var/lib/onecloud-printer/backup/`
- Backup contents: pre-deployment config files, dpkg package state snapshot, backup timestamp, SHA-256 manifest
- SHA-256 manifest records at minimum: file relative path, file size, SHA-256 value
- Manifest is verified before restore; on checksum failure: stop automatic restore, preserve original backup, generate error report
- Uninstall performs one full backup before removing anything
- Only stops/removes services and files created by this project; does NOT uninstall system-level CUPS, SANE, or Avahi
- Unique backup is never placed in a project install directory that would be deleted during uninstall
- Uninstall outputs an uninstall report and a restore report

### Evidence Levels

`IMPLEMENTED` records implementation status. `SYNTAX_CHECKED`, `OFFLINE_TESTED` and `SIMULATED_INSTALL` each record the tested revision, environment and result. Bash CI covers script checks, offline tests, the UID 0 configuration boundary and simulated lifecycle checks.

OneCloud functionality, SCX-4521F hardware, real client printing and real client scanning have separate acceptance criteria. See the [acceptance checklist](acceptance-checklist.md#evidence-levels) for definitions and status.

## H. On-Site Unattended Test Design

- User carries OneCloud to the SCX-4521F location
- Only power, USB, and Ethernet need to be connected
- Device automatically boots, detects, and saves report to `/var/lib/onecloud-printer/reports/`
- User carries OneCloud back and reads report offline
- No SSH, monitor, keyboard, or internet required

### On-Site Test Safety

- Defaults: `AUTO_PRINT_TEST=0` / `AUTO_SCAN_TEST=0` / `AUTO_ADF_TEST=0`
- Prohibit automatic test page printing, automatic scanning, and automatic ADF feed

## I. Project Directory Structure

```
Linux-Printer-SCX-4521F/
├── README.md                      # English README
├── README.zh-CN.md                # Chinese README
├── LICENSE                        # MIT
├── THIRD-PARTY-NOTICES.md         # Third-party license notices
├── .gitignore
├── licenses/                      # Third-party license texts
│   └── README.md
├── docs/
│   ├── plan.txt                   # Original requirements document (preserved unchanged)
│   ├── PLAN.md                    # English implementation plan
│   ├── PLAN.zh-CN.md              # Chinese implementation plan
│   ├── hardware-report.md         # Phase 0 hardware report
│   ├── acceptance-checklist.md    # Acceptance checklist
│   └── risk-register.md           # Risk register
├── install/                       # Created in Phase 1
├── config/                        # Created in Phase 1
├── src/                           # Created in Phase 2
├── test/                          # Created in Phase 1
```

## J. Phased Development Tasks

### Phase 0: Environment Survey (COMPLETED_WITH_PENDING_ITEM)

- **Host hardware survey: COMPLETED**
- **Printer USB identification: PENDING**

- [x] CPU architecture confirmed: armhf / ARMv7
- [x] Memory confirmed: 981 MiB
- [x] Storage confirmed: 6.9 GB eMMC, 5.5 GB available
- [x] USB controller confirmed: 2× dwc2
- [x] Armbian version confirmed: 25.11.0-trunk bookworm
- [x] Kernel version confirmed: 6.12.43-current-meson
- [x] Network interface confirmed: eth0 UP
- [ ] USB printer identification (requires connecting SCX-4521F)

**Output**: docs/hardware-report.md (generated)

### Phase 1: Project Foundation Architecture

The Phase 1 foundation is implemented. Functional OneCloud and printer hardware acceptance remain `NOT_TESTED`.

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| Create directory structure | Project skeleton | src/, config/, install/, test/ | mkdir | Phase 0 | Directory check | Directories exist | Recreate |
| Build environment detection | Confirm compile target and toolchain | src/build-detect.sh | dpkg --print-architecture, dpkg --print-foreign-architectures, gcc -dumpmachine, getconf LONG_BIT | Phase 0 | Execute script | Actual output recorded to report | Use actual result to determine compile target |
| systemd service definitions | Autostart | install/*.service | systemd unit | Directories | systemd-analyze verify | 3 service files parse | Fix syntax |
| udev rules | USB hotplug | install/*.rules | udev | systemd | udevadm test | Rules parse | Fix rules |
| Config file templates | Configurable parameters | config/*.conf | bash/shell | Directories | Syntax check | Config parses | Fix format |
| Log and report framework | Persistence | src/*.sh | bash, fsync | Config files | Offline execution | Report writes successfully | Fix path/permissions |
| One-click install script | Deployment | install/install.sh | bash, systemctl | All above | Clean environment install | Services start | Rollback script |

### Phase 2: Print Driver

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| SpliX compilation | Build for the detected target | src/splix/ | GCC, make | Phase 1 | Compile success | .so produced | Try foo2zjs |
| PPD configuration | CUPS queue | config/*.ppd | PPD | SpliX compile | lpadmin | Queue created | Find alternative PPD |
| USB identification | Confirm device | src/usb-detect.sh | lsusb, udev | Phase 1 | lsusb | 04e8:3419 appears | Reconnect |
| CUPS queue | Print queue | src/cups-setup.sh | lpadmin | USB + PPD | lpstat | Queue exists | Manual debug |
| Print test | Confirm printing | src/print-test.sh | lp | CUPS queue | Print test page | Paper output | Check SpliX log |

### Phase 3: Network Printing

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| Avahi install | mDNS discovery | config/avahi/ | avahi-daemon | Phase 2 | systemctl status | Service running | Check config |
| AirPrint declaration | iOS/macOS compat | config/avahi/*.service | mDNS | Avahi running | dns-sd query | Service discoverable | Fix config |
| IPP confirmation | Network printing | config/cups/ | IPP | CUPS running | ipptool | Print executable | Fix CUPS config |
| Client verification | Multi-platform | test/client-test.sh | Various clients | Phase 2+3 | Actual print | Success on each platform | Record failed platform |

**Client Acceptance Criteria**:
- Windows: Discover printer via IPP or mDNS and print successfully
- Android (Mopria): Discover printer via mDNS and print successfully
- iOS/macOS (AirPrint): Discover printer via mDNS and print successfully
- Linux: Connect to printer via IPP directly and print successfully

### Phase 4: Scan Driver

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| SANE install | Scan framework | config/sane/ | apt install | Phase 1 | scanimage -L | Backend loaded | Check deps |
| xerox_mfp research | Backend config | src/sane-research.md | SANE docs | SANE install | Documentation review | Config method clear | Record findings |
| USB scan detection | Confirm scanner | src/scan-detect.sh | sane-find-scanner | USB identification | sane-find-scanner | Scanner appears | Check USB |
| SANE enumeration | Device enumeration | src/scan-detect.sh | scanimage -L | SANE install | scanimage -L | Device list non-empty | Check backend config |
| Actual scan | Flatbed scan | src/scan-flat.sh | scanimage | SANE enumeration | scanimage | Image file generated | Check backend log |
| ADF scan | Auto feed | src/scan-adf.sh | scanadf or equivalent | Actual scan | scanadf | Multi-page files generated | Check ADF status |

### Phase 5: Network Scanning

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| AirSane research | eSCL approach | src/airsane-research.md | AirSane docs | Phase 4 | Compile test | Service starts | Try saned |
| AirSane compilation | Build for the detected target | src/airsane/ | GCC, make | Phase 4 | Compile success | Executable produced | Check deps |
| mDNS declaration | Scan discovery | config/avahi/ | mDNS | AirSane running | dns-sd query | Service discoverable | Fix config |
| saned alternative | Network scan | config/saned/ | saned | Phase 4 | scanimage -T | Remote scan | Record limitations |
| Multi-page PDF | ADF export | src/pdf-merge.sh | pdfunite/ImageMagick | ADF scan | Merge test | PDF file generated | Check format |

### Phase 6: On-Site Automated Acceptance

- Carry OneCloud to the SCX-4521F location
- Only connect power, USB, and Ethernet
- Device automatically boots, detects, and saves report
- User carries OneCloud back and reads report
- All items verified against acceptance-checklist.md

### Phase 7: Final Delivery

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| One-click install | User deployment | install/install.sh | bash, systemctl | Phase 6 | Clean env install | All services run | Rollback |
| One-click uninstall | Safe removal | install/uninstall.sh | bash, systemctl | Phase 6 | Clean env uninstall | No residue | Manual cleanup |
| Autostart | No intervention | install/*.service | systemd | Phase 6 | systemctl is-enabled | enabled | Check deps |
| Full diagnostics | Fault localization | src/diagnose.sh | bash, systemctl | Phase 1 | Offline execution | Report generated | Check paths |
| Chinese documentation | User manual | README.zh-CN.md | Markdown | Phase 7 | Link check | No dead links | Fix links |
| Version management | Traceability | CHANGELOG.md | Git | Phase 7 | git log | Commits queryable | Record |

## K. Acceptance Criteria per Phase

### Phase 0 (COMPLETED_WITH_PENDING_ITEM)

- **Host hardware survey: COMPLETED**
- **Printer USB identification: PENDING**

- [x] CPU architecture confirmed (armhf)
- [x] Memory confirmed (981 MiB)
- [x] Storage confirmed (6.9 GB eMMC)
- [x] USB controller confirmed (2× dwc2)
- [x] Armbian version confirmed (25.11.0-trunk bookworm)
- [x] Kernel version confirmed (6.12.43-current-meson)
- [x] Network interface confirmed (eth0 UP)
- [ ] USB printer identification (requires connecting SCX-4521F)

### Phase 1

- [ ] Directory structure exists
- [ ] Build environment detection output recorded
- [ ] 3 systemd service files parse
- [ ] udev rules parse
- [ ] Config file templates parse
- [ ] Log/report directory writable
- [ ] One-click install passes in clean environment

### Phase 2

- [ ] USB confirms 04e8:3419
- [ ] SpliX compiles for the toolchain-detected target
- [ ] PPD configured
- [ ] CUPS queue created
- [ ] Test page prints

### Phase 3

- [ ] Avahi service running
- [ ] Windows client discovers and prints
- [ ] Android (Mopria) client discovers and prints
- [ ] iOS/macOS (AirPrint) client discovers and prints
- [ ] Linux client discovers and prints

### Phase 4

- [ ] SANE installed
- [ ] sane-find-scanner identifies scanner
- [ ] scanimage -L enumerates device
- [ ] scanimage actual scan succeeds
- [ ] ADF multi-page scan succeeds

### Phase 5

- [ ] AirSane compiles
- [ ] mDNS declares scan service
- [ ] Client discovers and scans
- [ ] saned alternative path verified
- [ ] Multi-page PDF merge succeeds

### Phase 6

- [ ] OneCloud auto-starts
- [ ] Detection completes without SSH
- [ ] Report persisted to /var/lib/onecloud-printer/reports/
- [ ] Report survives power cycle
- [ ] Hardware detection works without network

### Phase 7

- [ ] One-click install passes
- [ ] One-click uninstall passes
- [ ] Autostart passes
- [ ] Full diagnostics pass
- [ ] Chinese doc link check passes

## L. Major Technical Risks

| Risk | Severity | Mitigation |
|---|---|---|
| SpliX upstream ceased maintenance | Medium | Record version, maintain fork capability, investigate foo2zjs |
| SCX-4521F PPD not usable with the detected target/toolchain | High | Phase 2 compile test; fallback to foo2zjs |
| SANE xerox_mfp lacks support for 04e8:3419 | High | Phase 4 investigation; fallback to Samsung historical driver |
| AirSane compilation difficulty on the detected target/toolchain | Medium | Phase 5 compile test; fallback to saned |
| Insufficient memory for CUPS + SANE | Medium | Limit concurrency, disable unnecessary modules, monitor memory |
| Insufficient storage | Low | 5.5 GB available, sufficient; monitor disk |
| USB device delayed or unreliable | Medium | udev hotplug + 180s wait + bounded retries |
| Power loss corrupts report | Medium | Atomic write + mark INCOMPLETE after reboot |

## M. Hardware Information Required from User

The following was confirmed by Phase 0 on-device detection and does not need to be provided by the user:

- CPU architecture: armhf / ARMv7
- Memory: 981 MiB
- Storage: 6.9 GB eMMC, 5.5 GB available
- USB controller: 2× dwc2
- Armbian version: 25.11.0-trunk bookworm
- Kernel version: 6.12.43-current-meson
- Network interface: eth0

The following still requires user action or on-device verification:

- Whether SCX-4521F USB VID/PID is indeed 04e8:3419 (requires connecting printer and running lsusb)
- Whether SCX-4521F scan backend is usable (requires Phase 4 on-device test)

## N. Estimated Development Complexity and Dependencies

| Phase | Complexity | Key Dependencies |
|---|---|---|
| Phase 0 | Low (COMPLETED_WITH_PENDING_ITEM) | None |
| Phase 1 | Medium | systemd, bash |
| Phase 2 | High | SpliX (GPL-2.0), CUPS, GCC |
| Phase 3 | Medium | Avahi, CUPS |
| Phase 4 | High | SANE, SANE backends, GCC |
| Phase 5 | Medium-High | AirSane (GPL-3.0), Avahi, SANE |
| Phase 6 | Low | Phase 1-5 outputs |
| Phase 7 | Medium | All |

Overall complexity: Medium-High. Primary uncertainty is concentrated in Phase 2 (SpliX compilation and PPD usability) and Phase 4 (SANE backend compatibility).

## O. Final Deliverables

1. Complete open-source project repository (GitHub public)
2. Reproducible build install scripts
3. One-click install and one-click uninstall
4. Autostarting print and scan services
5. LAN network printing (Windows/Android/iOS/macOS/Linux)
6. LAN network scanning (AirSane/saned)
7. ADF multi-page scanning and PDF merge
8. Unattended diagnostic report system
9. Complete Chinese and English documentation
10. Risk register and acceptance checklist
11. Third-party license notices
12. Version management (Git)

---

## Appendix: Fact Boundary

This document strictly distinguishes three categories of information:

### Confirmed Facts (Phase 0 on-device detection)

- CPU architecture: armhf / ARMv7 (32-bit)
- CPU model: dual-core Cortex-A5
- Memory: 981 MiB
- Storage: 6.9 GB eMMC, 5.5 GB available
- USB controller: 2× dwc2
- Armbian: 25.11.0-trunk bookworm
- Kernel: 6.12.43-current-meson
- Device: Xunlei OneCloud
- CUPS/SANE/Avahi: none installed
- Printer USB: not connected (root hubs only)

### Inferences (based on documentation or community discussion, not on-device verified)

- SCX-4521F USB ID is 04e8:3419 (candidate value, requires connection to verify)
- SpliX supports SCX-4521F (upstream lists as Untested)
- SANE xerox_mfp may support SCX-4521F (requires on-device test)

### Pending On-Device Verification

- USB printer identification
- SpliX compilation and execution for the toolchain-detected target
- CUPS queue creation and actual printing
- SANE device enumeration, actual scan, and ADF scan
- AirSane network scanning
- Multi-platform client print compatibility
- Multi-page PDF merge
- Service recovery after power cycle
- Report persistence and power-loss protection
