# OneCloud Printer — Armbian Network Print & Scan Server

> Chinese version: [README.zh-CN.md](README.zh-CN.md)

Armbian-based network print and scan server for Xunlei OneCloud, connecting Samsung SCX-4521F MFP via USB.

The initial host survey was recorded at `b3714c0` on 2026-12-05. Later checks that day recorded printer USB identification (`04e8:3419`, completing Phase 0), deployment and printing. On-device scan evidence was recorded on 2026-12-07. See the [acceptance checklist](docs/acceptance-checklist.md).

---

## Overview

Connect Samsung SCX-4521F via USB to Armbian OneCloud and turn it into a fully automated, unattended, LAN print and scan server.

### Hardware

| Component | Detail |
|---|---|
| Host | Xunlei OneCloud |
| Architecture | armhf / ARMv7 (32-bit, confirmed in Phase 0) |
| Memory | 981 MiB |
| Storage | 6.9 GB eMMC |
| OS | Armbian 25.11.0-trunk bookworm (Debian 12) |
| Kernel | 6.12.43-current-meson |
| Printer | Samsung SCX-4521F (mono laser MFP with ADF) |
| USB | USB → SCX-4521F |
| Network | eth0 → LAN |

### Feature Goals

- Phone network printing (Mopria/AirPrint)
- Windows network printing
- macOS network printing
- Linux network printing
- Network scanning (AirSane/saned)
- Flatbed scanning
- ADF auto-feed scanning
- Multi-page scanning with PDF merge
- Unattended diagnostic reporting

### Key Constraints

- **Unattended on-device testing**: No SSH, monitor, or keyboard on site; device auto-starts, detects, and generates reports
- **Default prohibit auto print/scan/ADF feed** (`AUTO_PRINT_TEST=0` / `AUTO_SCAN_TEST=0` / `AUTO_ADF_TEST=0`)
- **Architecture confirmed as armhf** (not ARM64)
- **No Docker**

## Evidence Levels

Local checks and hosted CI results apply only to the revision or snapshot tested; neither replaces on-device acceptance. On-device acceptance tracks OneCloud behavior, SCX-4521F hardware, client printing and client scanning independently. See the [acceptance checklist](docs/acceptance-checklist.md#evidence-levels) for scope and current evidence.

No phone available? Run the [mobile protocol simulation](docs/network-printing.md#simulate-mobile-printing-without-a-phone). It checks IPP and DNS-SD prerequisites, not phone discovery or paper output. For real-device acceptance, see [AirPrint and Mopria](docs/network-printing.md#iphone-airprint-and-android-mopria).

## Configuration

The default configuration path is `/etc/onecloud-printer/onecloud-printer.conf`. At install time and runtime, the first nonempty override wins in this order: `OCP_CONFIG_FILE`, `ONECLOUD_CONFIG`, `ONECLOUD_CONFIG_FILE`. The first is the primary override and the other two are legacy aliases.

An external configuration supplied to the installer must exist. The installer validates and imports it into the deployment path and refuses to overwrite a different existing configuration. At runtime, you can explicitly override the read path. Reading an existing configuration requires Python 3. The secure reader opens and validates each path component using directory file descriptors. Persistent diagnostics use util-linux `flock` to serialize diagnostic report recovery and publication, including the status file. The lock does not cover uninstall or restore reports.

Keep `LOG_DIR` at `/var/log/onecloud-printer` or a subdirectory. Set `REPORT_DIR`, `STATUS_FILE`, and `BACKUP_DIR` to paths below `/var/lib/onecloud-printer`. These limits apply to environment overrides as well. Existing path components must be free of symlinks and writable only by their trusted owner. If `STATUS_FILE` exists, it must be a regular file.

## Roadmap

| Phase | Content | Status |
|---|---|---|
| Phase 0 | Environment survey | COMPLETED |
| Phase 0a | Host hardware survey | COMPLETED |
| Phase 0b | Printer USB identification | COMPLETED |
| Phase 1 | Project foundation architecture | Deployed on-device. Unit startup, configuration and report I/O, and udev rule matching verified. Automatic recovery after a power cycle verified. Physical hotplug pending |
| Phase 2 | Print driver (SpliX) | Native armhf build passed. The real USB queue uses the Debian package. Local USB job #1 completed and the user confirmed the printed page |
| Phase 3 | Network printing (IPP/Avahi/AirPrint/Mopria) | IPv4 IPP/DNS-SD verified. Windows independently received an mDNS PTR. Windows direct IPP job #2 and WSL Ubuntu direct IPP job #3 each produced one page, confirmed by the user. Windows system queue setup failed with `0x80070005`. AirPrint and Mopria server-side DNS-SD and IPP format checks passed. Phone discovery and paper output remain untested |
| Phase 4 | Scan driver (SANE/xerox_mfp) | Flatbed and two-page ADF scans verified with isolated Debian SANE 1.3.1-3 source build |
| Phase 5 | Network scanning (AirSane/saned) | AirSane deployed. Windows direct eSCL flatbed PNG and DNS-SD verified after reboot. Network ADF and native client apps pending |
| Phase 6 | On-site automated acceptance | Automatic reports and retention across boots verified on-device. Interrupted-write recovery and offline USB detection were exercised in simulations |
| Phase 7 | Final delivery | Deployment and recovery tooling tested. ADF output merged into a verified two-page PDF. Native client checks remain open |

Full plan: [docs/PLAN.md](docs/PLAN.md).

## Documentation

| File | Description |
|---|---|
| [README.md](README.md) | English README (this file) |
| [README.zh-CN.md](README.zh-CN.md) | Chinese README |
| [docs/PLAN.md](docs/PLAN.md) | English implementation plan |
| [docs/PLAN.zh-CN.md](docs/PLAN.zh-CN.md) | Chinese implementation plan |
| [docs/hardware-report.md](docs/hardware-report.md) | Phase 0 hardware report |
| [docs/acceptance-checklist.md](docs/acceptance-checklist.md) | Acceptance checklist |
| [docs/risk-register.md](docs/risk-register.md) | Risk register |
| [docs/network-printing.md](docs/network-printing.md) | Phase 3 network printing (IPP/AirPrint/Mopria) |
| [docs/drivers/splix.md](docs/drivers/splix.md) | SpliX candidate notes |
| [docs/drivers/sane.md](docs/drivers/sane.md) | SANE scan research |
| [docs/drivers/airsane.md](docs/drivers/airsane.md) | AirSane network scan research |
| [docs/drivers/foo2zjs.md](docs/drivers/foo2zjs.md) | foo2zjs alternative notes |
| [SECURITY.md](SECURITY.md) | Security policy and vulnerability reporting |
| [CHANGELOG.md](CHANGELOG.md) | Release history and source revision |
| [docs/plan.txt](docs/plan.txt) | Original requirements document |
| [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) | Third-party license notices |
| [LICENSE](LICENSE) | MIT license |

## Security Model

- This project is designed for a trusted LAN only. Do not expose IPP (631), eSCL (8090), or the CUPS administration port to the public internet or untrusted network segments.
- IPP printing on the LAN is unauthenticated by default; CUPS web administration requires HTTPS and administrator credentials.
- The supplied AirSane unit binds to eth0, uses a client allowlist, and disables the web interface.
- The saned template does not pre-authorize any client. Add an explicit client address and review the effective saned configuration before enabling the service.
- mDNS/DNS-SD does not protect against spoofing on the same network segment; a discovered service is not an authenticated service.
- Use trusted USB devices and restrict physical access to the OneCloud. VID/PID matching is not device authentication. See the [security policy](SECURITY.md#scope-notes).

## License

- Original code: MIT
- Third-party code: governed by respective licenses; see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)

## Technology Stack

| Component | Choice | Status |
|---|---|---|
| Print framework | CUPS | Installed `2.4.2-3+deb12u11`. Local USB queue and network IPP verified |
| Print driver | SpliX | Real queue uses Debian armhf `2.0.0+svn315-7` with the exact SCX-4521F PPD. Native build of the same version passed |
| Alternative driver | foo2zjs | Alternative research only; SCX-4521F support not claimed (see [docs/drivers/foo2zjs.md](docs/drivers/foo2zjs.md)) |
| Scan framework | SANE | Bookworm 1.2.1-2 installed on the test OneCloud |
| Scan backend | xerox_mfp (primary research) | Flatbed capture verified with the isolated 1.3.1-3 source build |
| Alternative backend | Samsung historical driver | Not investigated |
| Network scan | AirSane (priority research) | v0.4.16 deployed on armhf. Direct eSCL output verified |
| Alternative network scan | saned | Enumeration verified through saned in an isolated network |
| Service discovery | Avahi/mDNS | Installed `0.8-10+deb12u1`. DNS-SD and `_universal` verified on `eth0` IPv4 |

## Contributing

Feature contributions are paused while the project prepares for on-device acceptance. Documentation corrections and risk register additions are welcome.
