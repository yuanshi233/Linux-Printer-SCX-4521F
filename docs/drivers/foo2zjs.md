# foo2zjs alternative notes

Status: **alternative research only**. This project does not claim that foo2zjs supports the Samsung SCX-4521F.

## Verified upstream facts

- foo2zjs is under GPL-2.0-or-later per its README/COPYING: <https://github.com/OpenPrinting/foo2zjs> and <https://github.com/OpenPrinting/foo2zjs/blob/main-fixes/COPYING>.
- Its README's QPDL family lists Samsung CLP-300/315/325/365/600/610, CLX-2160/3160/3175, and Xerox Phaser 6110 variants, not SCX-4521F: <https://github.com/OpenPrinting/foo2zjs/blob/main-fixes/README>
- The current upstream is maintained by OpenPrinting at <https://github.com/OpenPrinting/foo2zjs>; the historical site is <http://foo2zjs.rkkda.com/>.

## Inference and open questions

- SCX-4521F must be checked against the actual printer command language before foo2zjs can be considered compatible.
- If foo2zjs is used, its relevant build/filter/PPD path and target compilation must be established from the selected upstream revision.
- A successful build or queue creation is not a print test.

## Licensing and maintenance risk

foo2zjs is a GPL family. Independent installation can coexist with MIT code, but bundling, linking, modification, or combined redistribution may create GPL obligations. See the repository risk register and third-party notices before distribution.

## Decision

Alternative candidate only. Do not substitute foo2zjs for SpliX without evidence that its supported language/filter path can drive SCX-4521F, followed by a real print test.