# SpliX candidate notes

Status: **research only**. SCX-4521F is listed by SpliX, but the project does not treat that listing as a hardware test.

## Verified upstream facts

- SpliX lists `SCX-4521F` in its supported-model table: <https://github.com/OpenPrinting/splix/blob/master/README.md>
- The repository publishes `ppd/scx4521f.ppd`; its `*cupsFilter` entry is `application/vnd.cups-raster 0 rastertoqpdl`: <https://github.com/OpenPrinting/splix/blob/master/ppd/scx4521f.ppd>
- The filter sources are `rastertoqpdl` and `pstoqpdl`. The build uses `pkg-config` for CUPS and, unless disabled, links `libjbig85` and `pthread`: <https://github.com/OpenPrinting/splix/blob/master/module.mk>
- The project is GPL-2.0. See <https://github.com/OpenPrinting/splix/blob/master/COPYING>.
- Upstream says, "Development is discontinued as most modern printers do not need drivers any more": <https://github.com/OpenPrinting/splix/blob/master/README.md>

The preceding support-list item is the public basis for describing SpliX as a **preferred candidate**, not as a verified driver. The local project's SCX-4521F official-status record remains **Untested**; do not promote it to Works without an on-device print test.

## Pending checks

- Confirm that the published PPD loads in the target CUPS version.
- Build both filters with the target's own compiler and libraries, then inspect linkage with `ldd`/`file`.
- Determine the actual target triple from `dpkg --print-architecture`, `dpkg --print-foreign-architectures`, `gcc -dumpmachine`, and `getconf LONG_BIT`; do not infer it from the CPU name.
- Confirm that the printer consumes the generated QPDL stream and produces paper.
- Confirm print quality, duplex/manual-feed behavior (if applicable), and page-size handling.

## Licensing and maintenance risk

SpliX is GPL-2.0. Keep it as a separately distributed component and preserve its notices. Do not relabel SpliX code as MIT or bundle GPL binaries with this MIT project without a distribution review.

Discontinued upstream development means target/CUPS compatibility may fail and security/build fixes may be unavailable. Record the exact source revision and keep a reproducible local build note if this candidate is adopted.

## Decision

Preferred candidate, **not selected or verified**. The Phase 2 acceptance target is an independently verified build and a real paper-output test; USB enumeration alone is insufficient.