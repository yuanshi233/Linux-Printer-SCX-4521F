# OneCloud Printer — Risk Register

## Open Risks

| # | Risk | Severity | Phase Affected | Mitigation | Status |
|---|---|---|---|---|---|
| R1 | SpliX upstream appears to have ceased active maintenance | Medium | Phase 2 | Record version, maintain fork capability, investigate foo2zjs as fallback | OPEN |
| R2 | SCX-4521F PPD may not compile or work on armhf | High | Phase 2 | Phase 2 compile test; fallback to foo2zjs | OPEN |
| R3 | SANE xerox_mfp may not support SCX-4521F (04e8:3419) | High | Phase 4 | Phase 4 investigation; fallback to Samsung historical driver | OPEN |
| R4 | AirSane may not compile or work on armhf | Medium | Phase 5 | Phase 5 compile test; fallback to saned | OPEN |
| R5 | Insufficient memory for concurrent CUPS + SANE | Medium | Phase 2-5 | Limit concurrency, disable unnecessary modules, monitor memory | OPEN |
| R6 | USB device delayed or unreliable connection | Medium | Phase 2, 4 | udev hotplug + configurable wait + bounded retries | OPEN |
| R7 | Power loss corrupts report | Medium | Phase 1, 6 | Atomic write flow; mark INCOMPLETE after reboot | OPEN |
| R8 | SpliX GPL-2.0 license incompatibility if code is mixed with MIT | Medium | Phase 2 | Do not bundle SpliX source; compile from source; keep licenses separate | OPEN |
| R9 | SCX-4521F USB ID 04e8:3419 unverified | High | Phase 2 | Connect printer and run lsusb on device | OPEN |
| R10 | SANE scan levels conflated (USB ≠ enumeration ≠ scan ≠ ADF) | Medium | Phase 4 | Four-level verification in acceptance-checklist | OPEN |

## Resolved Risks

| # | Risk | Resolution |
|---|---|---|
| — | CPU architecture unknown (ARM32 vs ARM64) | RESOLVED: Phase 0 confirmed armhf / ARMv7 |
| — | Memory unknown | RESOLVED: Phase 0 confirmed 981 MiB |
| — | Storage unknown | RESOLVED: Phase 0 confirmed 6.9 GB eMMC, 5.5 GB available |
| — | CUPS/SANE/Avahi installation state unknown | RESOLVED: Phase 0 confirmed none installed |
| — | OS version unknown | RESOLVED: Phase 0 confirmed Armbian 25.11.0-trunk bookworm |
| — | Kernel version unknown | RESOLVED: Phase 0 confirmed 6.12.43-current-meson |
| — | Docker necessity | RESOLVED: Excluded from initial deployment scope; native packages used |
