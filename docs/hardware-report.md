# Phase 0 Hardware Report

## 1. Test Environment

- Device: Xunlei OneCloud
- CPU: Amlogic Meson, Dual-core Cortex-A5 (0xc05)
- Architecture: armhf (ARMv7, 32-bit)
- Memory: 981 MiB total / 665 MiB free
- Storage: 6.9 GB eMMC / 5.5 GB available
- Kernel: 6.12.43-current-meson
- OS: Armbian 25.11.0-trunk (Debian 12 Bookworm)
- systemd: 252
- Network interface: eth0
- IP address: REDACTED (private LAN address)

## 2. USB Hardware

- USB controllers: 2 × dwc2 (Amlogic Meson OTG)
- Detected USB devices: 2 root hubs only
- Samsung SCX-4521F: NOT_DETECTED
- Expected USB VID/PID: 04e8:3419 (NOT_VERIFIED)

The printer was not connected during Phase 0. Its USB identification and functionality remain untested.

## 3. Installed Services

| Component | Status |
|---|---|
| CUPS | NOT_INSTALLED |
| SANE | NOT_INSTALLED |
| Avahi | NOT_INSTALLED |

## 4. Boot Information

- boot_id: REDACTED

## 5. Engineering Decisions

1. Target architecture is armhf / ARMv7.
2. Do not assume aarch64 compatibility or availability.
3. Investigate native ARMv7 compilation before selecting cross-compilation.
4. Apply memory and concurrency limits to printing and scanning services.
5. Keep Docker outside the initial deployment scope.
6. Recheck USB identification after connecting the SCX-4521F.

## 6. Outstanding Tests at Initial Survey

At the initial survey, these functional checks were `NOT_TESTED`:

- USB printer identification
- CUPS installation and startup
- SpliX compilation and actual printing
- SANE backend detection
- Actual flatbed scanning
- ADF multi-page scanning
- AirSane network scanning
- Network printing from Windows, Android, iOS/macOS and Linux

This report records the supplied Phase 0 hardware observations only. It does not claim that printing or scanning functionality has been verified.

## 7. Connected-Printer Follow-up (2026-12-05)

- `lsusb` reported Samsung `04e8:3419`. Sysfs reported `SCX-4x21 Series`, with
  USB printer-class interface `07` bound to `usblp`.
- The installed project diagnostic reported USB `DETECTED`. This completes the
  pending Phase 0 USB identification item.
- Native toolchain probes returned `armhf`, `arm-linux-gnueabihf`, and `32`
  for the package architecture, GCC target and word size, respectively.
- CUPS and Avahi were subsequently installed for the Phase 2–3 test. SANE
  and scanner operation were outside that test. See the
  [acceptance checklist](acceptance-checklist.md) for print evidence and open
  tests. Device addresses and hardware identifiers are kept in local reports.
