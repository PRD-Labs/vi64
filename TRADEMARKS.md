# PRD Labs' name and logo

"PRD Labs" and the PRD Labs logo (a hexagon holding the letters P, R and D
in red, green and blue, over the words PRD LABS) are trademarks of PRD Labs.

## What the GPL covers, and what it does not

vi64, SLICE, SPLICE, SPELL, DICT and CONV, their source, their documentation
and the build and test tools in this repository are free software under the
GNU General Public License, version 3 or later (`COPYING`).

The GPL is a copyright license: it gives no rights to trademarks. As an
additional term under section 7(e) of the GPL, the license of this software
grants no rights under trademark law to the PRD Labs name or logo. Every
source file says so under its license notice.

The logo is kept apart from the code:

* `brand/prd-labs-logo.png` is the logo; `brand/splash.png` is the logo
  drawn for the C64's screen.
* `SPLASH` on the disk (`release/splash.prg`) is that picture as a data
  file for the C64, made from `brand/splash.png` by `tools/mksplash.py`. It
  holds no program code.
* These files are not under the GPL. They are copyright PRD Labs, all
  rights reserved, except as allowed below.
* The programs do not need them. The code that shows a splash screen is GPL
  code; it shows whatever `SPLASH` file it finds, and without one the tools
  start without a splash screen. Without `brand/splash.png` the build makes
  a disk without `SPLASH`.

## What you may do

* Pass on the unchanged `SPLASH` file and the unchanged files in `brand/`
  together with unchanged copies of vi64 and its tools, such as the release
  disk `vi64.d64` and this repository.
* Keep the copyright notices that name PRD Labs, in the source, in the
  documentation and on vi64's start screen, as the GPL asks. Keeping them is
  not a use of the trademark.
* Say truthfully that your work is based on vi64 by PRD Labs.

## What needs PRD Labs' permission

* Passing on a changed version of the programs with the `SPLASH` file or
  the logo, or under the PRD Labs name. Take `SPLASH` off your disk (or put
  your own picture there), leave `brand/` out, and do not present your
  version as a PRD Labs release.
* Changing the logo, or using the name or the logo for anything else.

Ask PRD Labs for permission through the project's repository.
