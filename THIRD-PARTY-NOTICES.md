# Third-Party Notices

This document lists third-party open-source projects that this project may use, their licenses, and their usage status.

No third-party code is currently bundled or redistributed in this repository. Each entry below records a project that will be investigated or potentially used in later development phases. When third-party code is actually introduced, this file will be updated with version, checksum, and compilation method, and the corresponding license text will be placed in the `licenses/` directory.

## SpliX

- Project: https://github.com/OpenPrinting/splix
- License: GPL-2.0
- Status: Investigation in progress. Candidate print driver for Samsung SCX-4521F (listed as Untested upstream).
- Usage: If adopted, source code will be compiled natively on ARMv7 (armhf). License text will be placed in `licenses/splix/`.
- Note: This project will NOT redistribute SpliX binaries or source code. Users are expected to compile from source.

## foo2zjs

- Project: http://foo2zjs.rkkda.com/
- License: GPL-2.0
- Status: Alternative print driver under investigation. Not yet selected.

## SANE

- Project: https://gitlab.com/sane-project/backends
- License: GPL-2.0 (with special exceptions for some backends)
- Status: Investigation in progress. Provides the scanning framework and backends including `xerox_mfp`.
- Usage: Installed from Debian package manager on the target device. Not bundled or redistributed.

## AirSane

- Project: https://github.com/simtronyx/AirSane
- License: GPL-3.0
- Status: Investigation in progress. Candidate network scanning solution providing eSCL/AirScan.
- Usage: If adopted, source code will be compiled natively on ARMv7 (armhf). License text will be placed in `licenses/airsane/`.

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
