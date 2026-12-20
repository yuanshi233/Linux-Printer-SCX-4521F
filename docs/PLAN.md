# OneCloud Printer — Complete Project Implementation Plan

> Chinese version: [PLAN.zh-CN.md](PLAN.zh-CN.md)

**Project Goal**: Connect Samsung SCX-4521F via USB to Armbian OneCloud and turn it into a fully automated, unattended, LAN print and scan server.

The initial host survey was recorded at `b3714c0` on 2026-12-05. Later checks that day recorded printer USB identification (`04e8:3419`, completing Phase 0), deployment and printing. On-device scan evidence was recorded on 2026-12-07. See the [acceptance checklist](acceptance-checklist.md).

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
| Print driver | SpliX | Debian armhf package exercised on the SCX-4521F USB queue and native source build passed |
| Alternative driver | foo2zjs | Researched candidate; SCX-4521F compatibility unverified |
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
- Debian armhf SpliX `2.0.0+svn315-7` was used with the exact SCX-4521F PPD. The package supplied the filters used by the live queue.
- Upstream activity remains a maintenance risk. Phase 2 records the native build and the separate USB job result.

### foo2zjs

See the [foo2zjs research notes](drivers/foo2zjs.md) for licensing and the upstream model list. Confirm the printer language and a real print before treating it as a usable fallback.

### Uncertain Items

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
| 1 | USB detection (lsusb confirms 04e8:3419) | DETECTED (SCX-4x21 Series) |
| 2 | SANE device enumeration (`scanimage -L`) | DETECTED after manual USB reset (`xerox_mfp`) |
| 3 | Local flatbed scan (`scanimage`) | PASS with the isolated Debian SANE `1.3.1-3` build; Bookworm backend timed out |
| 4 | Local ADF scan (`scanimage`) | PASS with the same isolated build; two validated pages |

**Invariants**:
- USB identification success ≠ scan success
- SANE enumeration success ≠ actual scan success
- Actual scan success ≠ ADF scan success

## E. ARM Compatibility Analysis

- Phase 0 confirmed: armhf / ARMv7 (32-bit), dual-core Cortex-A5
- Toolchain detection is the authoritative source for build-target selection; do not hardcode `armv7hf` from the CPU model
- Phase 1 recorded the native build environment as `armhf`, `arm-linux-gnueabihf`, and 32-bit.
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

Each detection item records its state independently; states are NOT merged. A Phase 0 summary uses a separate completion contract: the host survey is `COMPLETED` or `INCOMPLETE`, USB is `DETECTED` or `PENDING`, and the overall summary is `COMPLETED`, `COMPLETED_WITH_PENDING_ITEM`, or `INCOMPLETE`. The writer rejects inconsistent combinations; none implies a successful print or scan.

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
- Uninstall backs up the project configuration and managed files before removal
- Setup and removal use the same project file inventory. Removal preserves other local files and the system CUPS, SANE, and Avahi packages.
- Unique backup is never placed in a project install directory that would be deleted during uninstall
- Uninstall outputs an uninstall report and a restore report

### Evidence Levels

`IMPLEMENTED` records implementation status. `SYNTAX_CHECKED`, `OFFLINE_TESTED` and `SIMULATED_INSTALL` each record the tested revision, environment and result. The Bash CI workflow defines script checks, offline tests, UID 0 configuration checks and simulated lifecycle checks. A hosted run is evidence only for its recorded revision; CodeQL is configured for GitHub Actions, not Bash.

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

### Phase 0: Environment Survey (COMPLETED)

- **Host hardware survey: COMPLETED**
- **Printer USB identification: COMPLETED** (`04e8:3419`, SCX-4x21 Series)

- [x] CPU architecture confirmed: armhf / ARMv7
- [x] Memory confirmed: 981 MiB
- [x] Storage confirmed: 6.9 GB eMMC, 5.5 GB available
- [x] USB controller confirmed: 2× dwc2
- [x] Armbian version confirmed: 25.11.0-trunk bookworm
- [x] Kernel version confirmed: 6.12.43-current-meson
- [x] Network interface confirmed: eth0 UP
- [x] USB printer identified (`04e8:3419`, SCX-4x21 Series)

**Output**: docs/hardware-report.md (generated)

### Phase 1: Project Foundation Architecture

The foundation was deployed on the OneCloud. `systemd-analyze verify` passed, the diagnose and printer units started, and configuration and report reads and writes were verified. `udevadm info` showed the expected `SYSTEMD_WANTS` for the connected printer. After a power cycle, the diagnostic and printer units completed automatically, the new report detected the USB printer, and CUPS, LAN IPP and Avahi discovery were available. Physical hotplug remains `NOT_TESTED`.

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

The native armhf build of SpliX `2.0.0+svn315-7` passed. Source obtained through a signed Debian source index produced `rastertoqpdl` and `pstoqpdl`; `file` identified both as ELF 32-bit ARM EABI5 hard-float. The real USB queue `onecloud-scx4521f` uses the installed Debian armhf package and exact SCX-4521F PPD. Local job #1 reached IPP `completed` with `job-impressions-completed=1`. The user confirmed that job #1 produced its physical test page.

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| SpliX compilation | Build for the detected target | Debian source package | GCC, make | Phase 1 | Native build and `file` | ARM hard-float `rastertoqpdl` and `pstoqpdl` | Evaluate foo2zjs separately before switching |
| PPD configuration | CUPS queue | Debian SpliX package | PPD | Installed package | lpadmin | Queue created | Find alternative PPD |
| USB identification | Confirm device | src/usb-detect.sh | lsusb, udev | Phase 1 | lsusb | 04e8:3419 appears | Reconnect |
| CUPS queue | Print queue | src/cups-setup.sh | lpadmin | USB + PPD | lpstat | Queue exists | Manual debug |
| Print test | Confirm printing | src/print-test.sh | lp | CUPS queue | Print test page | Paper output | Check SpliX log |

### Phase 3: Network Printing

CUPS `2.4.2-3+deb12u11` listens on LAN IPv4 and loopback. Web administration requires HTTPS and a CUPS system administrator on the local network. Avahi `0.8-10+deb12u1` is limited to `eth0` and IPv4. LAN IPP, DNS-SD, and `_universal` were verified. Windows independently received an mDNS PTR. Windows native curl queried IPP and submitted job #2, and WSL Ubuntu queried IPP and submitted job #3 over LAN. Both jobs reached IPP `completed` with `job-impressions-completed=1`. Adding the Windows system queue failed with `0x80070005`. The user confirmed that jobs #2 and #3 each produced a page. Android and iOS/macOS client acceptance remains `NOT_TESTED`.

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| Avahi install | mDNS discovery | config/avahi/ | avahi-daemon | Phase 2 | systemctl status | Service running | Check config |
| AirPrint declaration | iOS/macOS discovery | CUPS DNS-SD via Avahi | mDNS | Shared CUPS queue | Browse `_universal` | Service is advertised | Check configuration |
| IPP confirmation | Network printing | config/cups/ | IPP | CUPS running | ipptool | Print executable | Fix CUPS config |
| Client verification | Multi-platform | src/network/client-acceptance.sh | Independent clients | Phases 2–3 | Client connection and observed output | Record each outcome separately | Record failed platform |

**Client Acceptance Criteria**:
- Windows: Add the system queue by explicit IPP URI and observe physical output. Record direct IPP jobs separately.
- Android (Mopria): Discover printer via mDNS and print successfully
- iOS/macOS (AirPrint): Discover printer via mDNS and print successfully
- Linux: Connect to printer via IPP directly and print successfully

### Phase 4: Scan Driver

On 2026-12-07, Bookworm SANE 1.2.1-2 detected USB `04e8:3419` and enumerated the scanner through `xerox_mfp` after USB reset. The device declared `Flatbed`, `ADF`, and `Auto`. Bookworm acquisition timed out at `RESERVE_UNIT`. A separate build from Debian `sane-backends` source revision `1.3.1-3` produced a validated 852 × 1156 grayscale PNG. With two operator-loaded sheets, the same runtime produced two valid 1284 × 2075 grayscale PNGs using explicit `ADF` and `--batch-count=2`.

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| SANE install | Scan framework | config/sane/ | apt install | Phase 1 | scanimage -L | Backend loaded | Check deps |
| xerox_mfp research | Backend config | src/sane-research.md | SANE docs | SANE install | Documentation review | Config method clear | Record findings |
| USB scan detection | Confirm scanner | src/scan-detect.sh | sane-find-scanner | USB identification | sane-find-scanner | Scanner appears | Check USB |
| SANE enumeration | Device enumeration | src/scan-detect.sh | scanimage -L | SANE install | scanimage -L | Device list non-empty | Check backend config |
| Actual scan | Flatbed scan | src/scan-flat.sh | scanimage | SANE enumeration | scanimage | Image file generated | Check backend log |
| ADF scan | Auto feed | src/scan-adf.sh | scanadf or equivalent | Actual scan | scanadf | Multi-page files generated | Check ADF status |

### Phase 5: Network Scanning

AirSane v0.4.16 built on armhf. The installed service advertises `_uscan._tcp`. With the isolated SANE build, a Windows LAN client obtained and validated a flatbed PNG through eSCL, including after a software reboot. saned enumerated the device via an isolated loopback test. See [scan evidence](drivers/airsane.md).

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| AirSane research | eSCL approach | src/airsane-research.md | AirSane docs | Phase 4 | Compile test | Service starts | Try saned |
| AirSane compilation | Build for the detected target | src/airsane/ | GCC, make | Phase 4 | Compile success | Executable produced | Check deps |
| mDNS declaration | Scan discovery | config/avahi/ | mDNS | AirSane running | dns-sd query | Service discoverable | Fix config |
| saned alternative | Network scan | config/saned/ | saned | Phase 4 | scanimage -T | Remote scan | Record limitations |
| Multi-page PDF | ADF export | src/pdf-merge.sh | pdfunite/ImageMagick | ADF scan | Merge test | PDF file generated | Check format |

### Phase 6: On-Site Automated Acceptance

On-device evidence covers auto-start, unattended USB detection, and complete reports retained across boots. An isolated network namespace and an injected partial report verified no-network USB detection and recovery without altering the preceding complete report.

- Carry OneCloud to the SCX-4521F location
- Only connect power, USB, and Ethernet
- Device automatically boots, detects, and saves report
- User carries OneCloud back and reads report
- All items verified against acceptance-checklist.md

### Phase 7: Final Delivery

Candidate lifecycle checks use an isolated installation root. The [changelog](../CHANGELOG.md) records the released source revision; the acceptance checklist tracks open hardware and client checks. For a new release, record the exact tag and commit, verification runs, and any published artifacts and signatures. Keep existing tags unchanged.

| Task | Purpose | Files | Technology | Prerequisites | Test Method | Acceptance | Failure Handling |
|---|---|---|---|---|---|---|---|
| One-click install | User deployment | install/install.sh | bash, systemctl | Phase 6 | Clean env install | All services run | Rollback |
| One-click uninstall | Safe removal | install/uninstall.sh | bash, systemctl | Phase 6 | Clean env uninstall | No residue | Manual cleanup |
| Autostart | No intervention | install/*.service | systemd | Phase 6 | systemctl is-enabled | enabled | Check deps |
| Full diagnostics | Fault localization | src/diagnose.sh | bash, systemctl | Phase 1 | Offline execution | Report generated | Check paths |
| Chinese documentation | User manual | README.zh-CN.md | Markdown | Phase 7 | Link check | No dead links | Fix links |
| Version management | Traceability | CHANGELOG.md | Git | Phase 7 | git log | Commits queryable | Record |

## K. Acceptance Criteria per Phase

### Phase 0 (COMPLETED)

- **Host hardware survey: COMPLETED**
- **Printer USB identification: COMPLETED** (`04e8:3419`, SCX-4x21 Series)

- [x] CPU architecture confirmed (armhf)
- [x] Memory confirmed (981 MiB)
- [x] Storage confirmed (6.9 GB eMMC)
- [x] USB controller confirmed (2× dwc2)
- [x] Armbian version confirmed (25.11.0-trunk bookworm)
- [x] Kernel version confirmed (6.12.43-current-meson)
- [x] Network interface confirmed (eth0 UP)
- [x] USB printer identified (`04e8:3419`, SCX-4x21 Series)

### Phase 1

- [x] Live deployment and build environment recorded
- [x] systemd verification and diagnose/printer startup
- [x] Deployed configuration and report reads and writes
- [x] udev `SYSTEMD_WANTS` matches the connected printer
- [x] Automatic startup and LAN printing service availability after a power cycle
- [ ] Physical USB hotplug

### Phase 2

- [x] USB confirms `04e8:3419`
- [x] Native armhf SpliX build
- [x] Exact PPD and real USB CUPS queue configured
- [x] Local job #1 reached IPP `completed`
- [x] Local test page confirmed by the user

### Phase 3

- [x] Avahi, LAN IPP, DNS-SD, and `_universal` verified
- [x] Windows received an mDNS PTR and the user confirmed output from direct IPP job #2
- [x] WSL Ubuntu queried IPP over LAN and the user confirmed output from direct IPP job #3
- [ ] Windows system queue setup (`0x80070005`) and physical print
- [ ] Android Mopria and iOS/macOS AirPrint discovery and physical print
- [ ] Native Linux CUPS queue setup and physical print

### Phase 4

- [x] SANE installed and USB-level scanner probe verified
- [x] SANE enumeration and source options verified after USB reset
- [x] Flatbed yields a valid PNG using the isolated SANE source build
- [x] Local ADF scanned both sheets and both images passed validation

### Phase 5

- [x] AirSane builds and runs on OneCloud
- [x] `_uscan._tcp` publication and direct eSCL capabilities verified
- [x] saned enumeration verified in an isolated network
- [x] The two ADF pages were merged into a PDF and checked for page count and image order
- [x] Direct eSCL yields a valid flatbed PNG
- [ ] Native AirScan/Mopria Scan clients and network ADF acquisition

### Phase 6

- [x] Automatic startup, USB detection and reports retained across boots
- [x] Interrupted report recovery and isolated no-network USB detection tested
- [ ] Physical Ethernet-disconnected boot and interruption during an actual write

### Phase 7

- [x] Isolated install, uninstall, backup and restore regression tests
- [x] On-device diagnostics and autostart state checked
- [x] Bilingual documentation and release notes
- [ ] Network ADF and remaining native client checks

## L. Major Technical Risks

| Risk | Severity | Mitigation |
|---|---|---|
| SpliX upstream appears inactive | Medium | Record the version, retain the fork option, and track the researched but unverified foo2zjs candidate |
| SCX-4521F PPD not usable with the detected target/toolchain | High | Phase 2 compile test; validate protocol compatibility and physical output before switching drivers |
| SCX-4521F scan reliability across cold starts and network ADF remain open | High | Phase 4 investigation; fallback to Samsung historical driver |
| Native AirSane client compatibility and cold start remain open | Medium | Phase 5 compile test; fallback to saned |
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

- SCX-4521F network ADF acquisition and scanner recovery after a power loss

## N. Estimated Development Complexity and Dependencies

| Phase | Complexity | Key Dependencies |
|---|---|---|
| Phase 0 | Low (COMPLETED) | None |
| Phase 1 | Medium | systemd, bash |
| Phase 2 | High | SpliX (GPL-2.0), CUPS, GCC |
| Phase 3 | Medium | Avahi, CUPS |
| Phase 4 | High | SANE, SANE backends, GCC |
| Phase 5 | Medium-High | AirSane (GPL-3.0), Avahi, SANE |
| Phase 6 | Low | Phase 1-5 outputs |
| Phase 7 | Medium | All |

Remaining acceptance work includes native client compatibility, network ADF acquisition and scanner recovery after a power loss.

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
- USB printer: `04e8:3419` (SCX-4x21 Series)

### Inferences (based on documentation or community discussion, not on-device verified)

- SANE xerox_mfp may support SCX-4521F (requires on-device test)

### Pending On-Device Verification

- Windows system and native Linux CUPS queue setup and print tests
- Network ADF acquisition and scanner recovery after a physical power cycle
- AirSane network scanning
- Multi-platform client print compatibility
- Multi-page PDF export from a network ADF job
- Service recovery after power cycle
- Report persistence and power-loss protection
