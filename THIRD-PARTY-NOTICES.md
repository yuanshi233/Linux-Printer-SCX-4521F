# Third-Party Notices

This document lists third-party open-source projects that this project may use, their licenses, and their usage status.

No third-party code is currently bundled or redistributed in this repository. Each entry below records a project that is used, under investigation, or potentially used in later development phases. When third-party code is actually introduced, this file will be updated with version, checksum, and compilation method, and the corresponding license text will be placed in the `licenses/` directory.

## SpliX

- Project: https://github.com/OpenPrinting/splix
- License: GPL-2.0
- Status: Deployed. The real CUPS queue uses the Debian armhf package `2.0.0+svn315-7` with the exact SCX-4521F PPD; the local USB job #1 printed and the user confirmed the page (see README Phase 2). A native build of the same version passed as a separate check.
- Usage: Installed from the Debian package manager on the target device. Not bundled or redistributed. No SpliX source is bundled in this repository.
- Note: This project will NOT redistribute SpliX binaries or source code. The deployed queue uses the Debian package; compiling from source remains the fallback path, not the deployed path.

## foo2zjs

- Project: http://foo2zjs.rkkda.com/
- License: GPL-2.0
- Status: Alternative print driver under investigation. Not yet selected.

## SANE

- Project: https://gitlab.com/sane-project/backends
- License: GPL-2.0 (with special exceptions for some backends)
- Status: Deployed. Bookworm `1.2.1-2` is installed on the target device; an isolated source build of `1.3.1-3` verified flatbed and two-page ADF scans (see README Phase 4 and `docs/drivers/sane.md`).
- Usage: Installed from the Debian package manager on the target device. Not bundled or redistributed. The isolated source build is a separate test runtime; its source is not bundled in this repository.

## AirSane

- Project: https://github.com/simtronyx/AirSane
- License: GPL-3.0
- Status: Deployed. v0.4.16 was built natively on armhf from the pinned upstream release and deployed; a Windows direct eSCL flatbed scan was verified after reboot (see README Phase 5 and `docs/drivers/airsane.md`). Native client apps remain NOT_TESTED.
- Usage: Built natively on ARMv7 (armhf) from the pinned upstream v0.4.16 release and installed independently on the device. No AirSane source or binary is bundled in this repository.

## CUPS

- Project: https://github.com/OpenPrinting/cups
- License: Apache-2.0 (CUPS 2.x)
- Status: Installed from Debian package manager on the target device. Not bundled or redistributed.

## Avahi

- Project: https://github.com/avahi/avahi
- License: LGPL-2.1
- Status: Installed from Debian package manager on the target device. Not bundled or redistributed.

## Licensing Policy

- All original code in this project is licensed under MIT (see LICENSE).
- Third-party code retains its original license. GPL code is NOT relabeled as MIT.
- No closed-source Samsung drivers will be bundled or redistributed.
- When third-party code is introduced, the project version, checksum, and compilation method will be recorded in this file.
