# PRD Labs' logo

Copyright (C) 2026 PRD Labs. All rights reserved, except as `TRADEMARKS.md`
in the folder above allows. These files are **not** under the GPL that
covers the rest of the repository.

| File | What it is |
|---|---|
| `prd-labs-logo.png` | The logo, 1024 × 1024. |
| `splash.png` | The logo drawn for the C64: 320 × 200 in the C64's colours, black, white, red, green and blue, with one colour besides the black in each 8 × 8 cell. |

`splash.png` is the logo scaled to 31% and centred, each pixel set to the
C64 colour of the logo's part it falls in. Where two colours met in one
8 × 8 cell, the cell keeps the colour with the most pixels. `build.sh` turns
it into the `SPLASH` file with `tools/mksplash.py`; the tools show it as
they start (see "The splash screen" in the README).
