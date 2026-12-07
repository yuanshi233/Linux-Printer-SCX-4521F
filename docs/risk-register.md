# OneCloud Printer — Risk Register

## Open Risks

| # | Risk | Severity | Phase Affected | Mitigation | Status |
|---|---|---|---|---|---|
| R1 | SpliX upstream appears to have ceased active maintenance | Medium | Phase 2 | Record version, maintain fork capability, investigate foo2zjs as fallback | OPEN |
| R2 | SCX-4521F print quality and sustained operation remain unverified | High | Phase 2 | Native armhf SpliX build and three printed test pages confirmed. Assess print quality and sustained operation separately. | OPEN |
| R3 | SCX-4521F network ADF and cold-start scanner reliability remain unverified | High | Phase 4–5 | An isolated SANE source build produced valid flatbed images and a two-page local ADF batch. Verify network ADF and recovery after a physical power cycle. | OPEN |
| R4 | AirSane client access and discovery depend on scanner readiness | High | Phase 5 | Use the isolated SANE build, verify an eSCL image, and verify native client compatibility and recovery separately. | OPEN |
| R5 | Insufficient memory for concurrent CUPS + SANE | Medium | Phase 2-5 | Limit concurrency, disable unnecessary modules, monitor memory | OPEN |
| R6 | USB device delayed or unreliable connection | Medium | Phase 2, 4 | udev hotplug + configurable wait + bounded retries | OPEN |
| R7 | Power loss corrupts report | Medium | Phase 1, 6 | Atomic write flow; mark INCOMPLETE after reboot | OPEN |
| R8 | GPL compliance when integrating or redistributing third-party components | Medium | Phase 2, 5, 7 | Keep GPL components independently installed; do not bundle GPL binaries or source with MIT code without a distribution review; record notices and corresponding-source obligations | OPEN |
| R10 | SANE scan levels conflated (USB ≠ enumeration ≠ scan ≠ ADF) | Medium | Phase 4 | Four-level verification in acceptance-checklist | OPEN |
| R11 | Offline/simulated tests may be mistaken for hardware validation | High | All | Require evidence level on every acceptance item; keep service, job completion, physical output and client compatibility evidence separate | OPEN |

### R8 explanation

Independent installation of GPL-licensed components can be mere coexistence and does not by itself relicense this project's MIT code. If the project bundles, links, modifies, or redistributes those components together with its own code, GPL-2.0 or GPL-3.0 obligations may apply to the combined distribution, including license notices and corresponding-source availability. The exact obligations depend on the integration and distribution model and must be reviewed before release.

## Resolved Risks

| # | Risk | Resolution |
|---|---|---|
| R9 | SCX-4521F USB ID unverified | RESOLVED: `lsusb` and the installed diagnostic detected `04e8:3419` with the printer connected |
| — | CPU architecture unknown (ARM32 vs ARM64) | RESOLVED: Phase 0 confirmed armhf / ARMv7 |
| — | Memory unknown | RESOLVED: Phase 0 confirmed 981 MiB |
| — | Storage unknown | RESOLVED: Phase 0 confirmed 6.9 GB eMMC, 5.5 GB available |
| — | CUPS/SANE/Avahi installation state unknown | RESOLVED: Phase 0 confirmed none installed |
| — | OS version unknown | RESOLVED: Phase 0 confirmed Armbian 25.11.0-trunk bookworm |
| — | Kernel version unknown | RESOLVED: Phase 0 confirmed 6.12.43-current-meson |
| — | Docker necessity | RESOLVED: Excluded from initial deployment scope; native packages used |
