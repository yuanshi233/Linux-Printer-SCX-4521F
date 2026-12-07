# SANE scan research

## OneCloud results on 2026-12-07

| Check | Evidence |
|---|---|
| USB | `lsusb` and `sane-find-scanner` reported Samsung `04e8:3419` (SCX-4x21 Series). |
| SANE enumeration | Debian Bookworm SANE `1.2.1-2` initially timed out during `INQUIRY`. After a manual USB reset of the idle device, `xerox_mfp` enumerated `SAMSUNG/ORION`. |
| Source options | The device advertised `Flatbed`, `ADF`, and `Auto`. A query with `--source=Flatbed --all-options` confirmed `Flatbed`. |
| Flatbed image | `sane_start` failed with I/O error. Bulk read timed out at `RESERVE_UNIT`. A retry with the print interface temporarily unbound also failed. The print interface was rebound. A separate build from Debian `sane-backends` source `1.3.1-3` yielded a 3,762-byte 852 × 1156 grayscale PNG that passed validation. |
| ADF | The operator loaded two sheets. Explicit `--source=ADF` with a limit of two pages produced two valid 1284 × 2075 grayscale PNGs at 150 dpi. Each image was embedded in a separate PDF and merged in feed order. |

The upstream [xerox_mfp support description](https://gitlab.com/sane-project/backends/-/raw/master/doc/descriptions/xerox_mfp.desc) lists this device as **Untested**. Keep Samsung historical drivers as a separate candidate. The historical HP/Samsung ULD archive examined in this test contains `libsane-smfp` for i386 and x86_64. A compatible armhf component for this device has yet to be verified.

The successful runtime was linked from the separate build directory. The Debian source revision is `1.3.1-3`, although the generated `scanimage -V` still emits `1.2.1-debian`. The installed Bookworm libraries remain intact. Use the deployed AirSane endpoint for scanning or explicitly run the isolated frontend with its own `LD_LIBRARY_PATH` and `SANE_CONFIG_DIR` as described in the [AirSane notes](airsane.md).

## Operator checks

1. Run `lsusb -d 04e8:3419`, then `sane-find-scanner -q` and `scanimage -L`. Check the reported device and `scanimage -d <device> --all-options` before selecting a source.
2. If enumeration fails, reproduce from a fresh printer power cycle and capture `SANE_DEBUG_XEROX_MFP=15` output. Keep the shared print queue idle during scanner troubleshooting.
3. Run `src/scan/scan-flat.sh` with an explicit device, a `SCAN_TIMEOUT` in seconds, `AUTO_SCAN_TEST=1` for that process, and `--confirm`. The output must be nonempty and valid.
4. For ADF, load non-sensitive test pages, verify `ADF` is available, and use `src/scan/scan-adf.sh` with `AUTO_ADF_TEST=1`, `--confirm`, a timeout, and a new or empty output directory. Confirm page count, order, and completeness.

The detector and the boot service only probe. Both manual entry points default to skipping acquisition. Leave the automatic test flags at zero in the deployed configuration. SANE and its backends are independently installed under their respective licenses.
