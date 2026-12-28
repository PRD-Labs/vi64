vi64 v1 development kit
=======================
src/*.asm        editor source in seven parts (build.sh joins them into out/vi64.asm);
                 f_reu.asm is the REU driver, assembled at the start of the cache area
tools/acmelite.py  small ACME-compatible 6502 assembler used for the build
tools/c64sim.py    6502 + KERNAL (LOAD too; PLOT; RETURN on the last row scrolls)
                   + CBM DOS (SEQ/REL/@:/P/S/R/U/$) + REU simulator;
                   C64.add_drive() puts more drives on the bus; buffer
                   channels ("#") and U1 block reads from Drive.sectors, and
                   Drive.put_vlir() lays out a GEOS VLIR file there
tools/convref.py   CONV's conversions in Python (the tests' reference), and
                   the source of the character tables: src/tools/conv_tables.asm
                   (the core's) and src/tools/conv/NAME_tables.asm (the
                   modules'): python3 tools/convref.py --asm src/tools
                   (build.sh checks they agree)
tools/harness.py   drives the editor in the simulator with key strings
tools/mkd64.py     writes a .d64 image;  tools/mkhelp.py  help text -> PETSCII SEQ
tests/test_vi64.py, tests/test_more.py   scripted tests  (python3 tests/test_vi64.py)
tests/test_reu.py  REU tests (detection, read/write cache, write-behind, ':' flush,
                   collisions, full queue via the out/vi64_ring64 test build, power cuts)
tests/test_free.py free disk blocks in the top bar (5-minute jiffy timer, :w, failures)
tests/test_at.py   @ disk commands (prompt, :@ closing the file first, resets, errors)
tests/test_chains.py  the cache file itself: every chain (lines, line index,
                   free list) followed on the simulated disk, growth, trimming,
                   counted index records (split, join, pack), the write-behind
                   without an REU, broken chains, a disk that fills as the
                   index grows
VI64_REU=524288 python3 tests/test_vi64.py   runs any suite with a 512K REU attached
tests/fuzz2.py     randomized sessions:  python3 tests/fuzz2.py 0 40
tests/test_tools.py  SLICE and SPLICE (also with vi64 in the same simulated drive)
tests/test_spell.py  SPELL and DICT, on one simulated C64 (the dictionary's place
                   in RAM and the REU carry over from run to run), with vi64
                   making the caches and test_chains checking them after SPELL;
                   the rounds of letters run on out/spell_small (a 768-byte table)
tests/test_conv.py   CONV against tools/convref.py: every format pair, the
                   readers' odd cases, real geoWrite documents read with U1
                   from the simulated disk's blocks, CVT files taken apart
tests/test_splash.py the tools' splash screen (the simulator notes the video
                   chip at every jiffy: c64sim's vic_samples), good and bad
                   SPLASH files, and vi64's coloured copyright line
src/tools/         SLICE and SPLICE: t_head.asm (definitions) + slice.asm or
                   splice.asm + t_common.asm (shared routines, variables);
                   build.sh joins them into out/slice.asm and out/splice.asm.
                   SPELL and DICT: t_head.asm + spell.asm or dict.asm +
                   t_dict.asm (the dictionary: its place in RAM, the REU copy,
                   reading letters) + t_common.asm
                   CONV: t_head.asm + conv.asm + conv_tables.asm (made by
                   tools/convref.py) + t_common.asm, the core; and for each
                   format but PETSCII src/tools/conv/NAME.asm, whose
                   ";@@ common", ";@@ reader" and ";@@ writer" sections
                   (and NAME_tables.asm's) build.sh assembles after the
                   core's symbols (out/conv_syms.asm) into the modules
                   conv.r.NAME (at READER_AREA) and conv.w.NAME (at
                   WRITER_AREA); it checks each fits its area
doc/vi64help.txt   source of the VI64HELP file on the disk
tools/mksplash.py  makes the SPLASH file (the tools' splash screen) from a
                   320x200 PNG; its docstring describes the file
brand/             PRD Labs' logo and brand/splash.png: NOT under the GPL
                   (TRADEMARKS.md). Keep the logo out of the code: the
                   tools load SPLASH as data, and build without brand/
doc/manual_src.txt source of out/vi64-manual.txt, the plain-text manual
                   (tools/mkmanual.py: lines of at most 39 characters,
                   only characters that paste safely into VICE)

./build.sh       -> out/vi64.asm, out/vi64.prg, out/vi64.d64 (with SLICE, SPLICE,
                   SPELL, DICT, CONV and its modules, and SPLASH), out/slice.prg,
                   out/splice.prg, out/spell.prg, out/dict.prg, out/conv.prg,
                   out/conv.[rw].NAME.prg, out/splash.prg
                   (and the test build out/spell_small.prg)
With real ACME instead:  acme out/vi64.asm  (and acme out/slice.asm ... out/conv.asm)

Writing the source
------------------
The sources are written for a human reader. build.sh refuses to build
unless tools/asmlint.py passes and the comments are lined up
(tools/asmfmt.py --check). The house rules:

- Names say what a thing is: no anonymous +/- labels, no one- or
  two-letter labels, no numbered names (t3, ptr2). Local labels in a
  !zone start with a dot (.next_line).
- No hex values in instructions or data. A value gets a name where it is
  defined (PET_COLON = $3a, CPU_PORT = $01) and is used by that name.
  Binary (%00011111) and decimal are fine where the number itself is the
  meaning (a count, a bit mask), with a comment.
- Every branch, jump and call has a comment saying what it is for. Write
  the outcome ("the end of the line", "no room: give up"), not the machine
  state ("Z set").
- Every loop says why it loops: a comment on the loop's label or on a
  comment line just above it.
- ROM routines are named KERNAL_... (or BASIC_...), and every call of one
  has a comment starting "ROM:".
- The shared work bytes scratch0..scratch7 (the tools: scratch_a..f, scratch_long..3,
  scratch_word) are only used through local names that say what they
  hold:  .line_len = scratch5 . A global byte borrowed for another use
  gets a local name too, marked "(shared counter)" or "(shared pointer)".
- Comments start in column 32 (tools/asmfmt.py lines them up; it only
  changes whitespace, so the program assembles to the same bytes).

python3 tools/asmlint.py src/*.asm src/tools/*.asm   check the rules
python3 tools/asmfmt.py src/*.asm src/tools/*.asm    line up the comments

License: GPL-3.0-or-later (COPYING), copyright PRD Labs. Every source file
starts with the GPL notice, an SPDX-License-Identifier line and two lines
saying that the GPL grants no rights to the PRD Labs name and logo (an
additional term under GPL section 7(e); TRADEMARKS.md). Put the same block
at the top of any new file (";" comments in .asm, "#" in Python and shell,
after a "#!").

Contributions: you keep the copyright on what you contribute and license it
under GPL-3.0-or-later; there is no copyright assignment. Add your own
copyright line under PRD Labs' in the files you change. Releasing vi64
under a different license needs the consent of PRD Labs and every other
contributor whose work is in it (later GNU GPL versions are already allowed
by "or any later version").
