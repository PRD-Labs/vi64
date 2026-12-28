# vi64 v1 — a vi-style editor and text tools for the C64

vi64 is a set of programs for text files (SEQ files) on a Commodore 64:
the editor, and tools that cut big files into parts, join them again and
convert text between the C64 and other computers. All of them are on one
disk, `release/vi64.d64`, and each is loaded and run on its own.

| Program | What it does | More |
|---|---|---|
| **VI64** | A 40-column, vi-like screen editor for SEQ files. It edits through a REL file on the disk, so a file can be far larger than the C64's memory. | [Starting](#starting) |
| **SLICE** | Cuts a big SEQ file into numbered parts (`NOTES01`, `NOTES02` …) of as many lines as you ask for. | [Slice and splice](#slice-and-splice) |
| **SPLICE** | Joins the numbered parts back into one file, in order. | [Slice and splice](#slice-and-splice) |
| **CONV** | Converts a text file between PETSCII and other systems' formats: ASCII (PC, Unix, Macintosh, DEC, Acorn, Amiga), Apple II, Atari, CP/M, EBCDIC, Baudot, Sinclair, SpeedScript, geoWrite, IFF FTXT and screen dumps. | [Conv](#conv) |
| **SPELL** | Checks the spelling of a file against a dictionary you build up yourself, and puts the corrections into the file's vi64 cache. | [Spell and dict](#spell-and-dict) |
| **DICT** | Shows that dictionary a letter at a time, and adds, changes and removes words. | [Spell and dict](#spell-and-dict) |

```
LOAD"CONV",8       (or VI64, SLICE, SPLICE, SPELL, DICT; your drive number)
RUN
```

SLICE, SPLICE, SPELL, DICT and CONV start with a splash screen, PRD Labs'
logo, for three seconds (a key ends it sooner); see "The splash screen".
vi64 starts straight at its own start screen, where the copyright line
shows the P, R and D of PRD Labs in the logo's colours.

The programs work together. A file too long for vi64 is cut with SLICE,
edited a part at a time and joined again with SPLICE. A file from another
computer is converted to PETSCII with CONV, edited in vi64 and converted
back. All of them take file names the same way (`#9 name`, `3:name`,
`//dir/:name`) and send disk commands from their prompts, such as
`@cd//letters`.

**The editor.** vi64 edits through a REL file, which also stores the whole
edit state. When you quit and later reopen the file, your unsaved changes,
the cursor and the scroll position come back. The SEQ file is only
written when you give `:w`.

## Files

| File | What it is |
|---|---|
| `COPYING` | The GNU General Public License, version 3. |
| `release/vi64.d64` | Disk image with `VI64` (PRG), `VI64HELP` (a SEQ quick reference you can open in the editor), the companion tools `SLICE`, `SPLICE`, `SPELL`, `DICT` and `CONV` with its modules (`CONV.R.ASCII` … `CONV.W.IFF`), and `SPLASH`, the tools' splash screen. |
| `release/vi64.prg` | The program on its own (load address $0801). |
| `release/slice.prg`, `release/splice.prg` | The companion tools on their own; see "Slice and splice". |
| `release/spell.prg`, `release/dict.prg` | The spelling checker and the dictionary editor on their own; see "Spell and dict". |
| `release/conv.prg`, `release/conv-modules/` | The format converter on its own, and its 24 modules (copy them next to it); see "Conv". |
| `release/splash.prg` | The splash screen on its own (copy it next to the tools as `SPLASH`). PRD Labs' logo: not under the GPL, see `TRADEMARKS.md`. |
| `brand/`, `TRADEMARKS.md` | PRD Labs' logo and the splash screen's picture, which are not under the GPL, and the terms for the PRD Labs name and logo. |
| `src/` | The source in seven parts, ACME syntax. `./build.sh` joins them into `out/vi64.asm`, one file that `acme` can assemble, and builds `out/vi64.prg` and `out/vi64.d64`. `src/tools/` holds the companion tools (`out/slice.asm`, `out/splice.asm`, `out/spell.asm`, `out/dict.asm`, `out/conv.asm` after the build), and `src/tools/conv/` CONV's modules. |
| `tools/`, `tests/` | The assembler, the C64/CBM-DOS/REU simulator and the test suites used to check the editor; see `DEV-README.txt`. |
| `doc/vi64help.txt` | Source of the `VI64HELP` file on the disk. |

## Starting

Copy `VI64` to the CMD HD, then:

```
LOAD"VI64",12      (your drive number)
RUN
```

vi64 uses the drive it was loaded from and asks for a file name:

* `readme` opens README on the current partition.
* `3:readme` or `//letters/:readme` uses a partition or path prefix. vi64
  keeps the prefix for the cache file and for `:w`.
* `#9 readme` switches to drive 9. `#9` on its own just changes the drive.
* `@` followed by a disk command sends it to the drive, e.g. `@s:oldfile`,
  `@r:new=old`, `@i`, `@v`, `@cp3`, `@cd//letters`. `@` on its own shows
  the drive status. See "Disk commands" below.
* An empty name, or ←, returns to BASIC.

If the SEQ file does not exist, you get an empty buffer, and `:w` creates the file.

The start screen also says whether an REU was found. With an REU, starting
takes a moment longer while its cache is cleared: about half a second for
512 KB, about 3 seconds for 16 MB.

**Mind the disk space.** The cache keeps each line in 45-byte records, one
for every 40 characters (at least one per line), and the line index in one
more record per 20 lines. A new cache is 2 blocks and grows with the file.
With the SEQ file and room for `:w` to write its new copy, a 1541 disk holds
a file of about 1,290 lines of 40 characters. For big files use a 1581 or a
CMD native partition. See "How big a file you can edit" below.

## The REL cache

For `NAME` the cache is `NAME.vr` in the same place. Names longer than 13
characters use the first 10 characters, then `~`, two hex digits and `.vr`.

* **Opening:** if `NAME.vr` exists and belongs to `NAME`, vi64 loads the
  saved state, including unsaved edits, the cursor and the `[modified]`
  flag. Otherwise it builds the cache from the SEQ file.
* **Missing cache:** if `NAME.vr` has been deleted, vi64 rebuilds it from the
  SEQ file.
* **Foreign file:** a REL file with the cache name that is not a vi64 cache
  is never overwritten. You get an error instead.
* **What is held in RAM:** the line you are editing, changed lines waiting
  to be written, the line index (the order of the lines, read whole when the
  file opens), the list of reusable records and the header.
* **Flushing without an REU:** commands never wait for the disk. A changed
  line waits in the line cache, which doubles as the write buffer. After 2
  seconds without a key, vi64 writes what waits to `NAME.vr`: the changed
  lines one by one, then the index records that changed, the changed part
  of the free list, and the header. A key stops it at once; it carries on at
  the next pause. A reversed `*` shows in the top left corner while it
  writes. A waiting line is also written when its cache slot is needed for
  another line.
* **Flushing with an REU:** see the REU section. Changes go to the REU at
  once and reach the disk while you pause.
* **Everything at once:** typing `:` writes everything that waits before the
  command line opens. So do `:w`, quitting (`:q`, `:q!`, `:wq`, `ZZ`, `ZQ`),
  switching files with `:e`, and `:@`. `:e!` drops what is waiting, because
  the cache is rebuilt from the SEQ file anyway.
* **`:w`:** writes the whole buffer with `OPEN …,"@:NAME,S,W"` (or `@3:NAME`
  with a prefix), so the existing SEQ file is replaced.
* **Quitting:** quitting never deletes the REL file. `:q!` leaves your
  unsaved edits in the cache, so they are there the next time you open the
  file. `:e!` discards them and rebuilds the cache from the SEQ file.
* **Power loss without an REU:** a power cut loses what changed since the
  last 2-second pause (or `:`): the next open shows the state of that pause.
  A cut while vi64 is writing in a pause leaves a file that opens, marked
  `[unclean cache]`: the header is marked unclean before the first waiting
  record is written, and clean only after the last. You can carry on, or use
  `:e!` to go back to the SEQ file.
* **Power loss with an REU:** the REU is RAM too, so a power cut loses
  whatever was still waiting for the disk. The top bar shows how much room
  is left in the write cache (`reu n`). When it is back at the full number
  (960 for a 512 KB REU), everything is on disk. A cut while the queue is
  draining leaves a file that opens, marked `[unclean cache]`.
* **Cache size:** nothing is set aside in advance: the line index and the
  list of reusable records take records as they need them, from the same
  pool as the lines. Deleted lines free their records, and new lines reuse
  them before the file grows (up to 720 freed records are kept for reuse).
  The REL file never shrinks on disk. To shrink it, `:w`, then `:@s:name.vr`,
  then open the file again.

## Disk commands

Disk commands run only while no file is open, so a command can never meet
the cache file half-written or open. `i`, `v`, `uj`, `n` or a scratch is
then as safe as from BASIC.

* **At the file prompt:** `@cmd` sends `cmd` on the command channel, exactly
  as typed, and shows the drive status below. `@` alone shows the status.
  The prompt comes back, so you can send several commands. After `@cp3` or
  `@cd//letters`, the next file name is looked up in the new partition or
  directory.
* **While editing:** `:@cmd` first writes everything to the cache and closes
  the file, then sends `cmd` at the file prompt. Your edits stay in the
  cache, as after `:q`. Typing the name again brings back the buffer, the
  cursor and unsaved changes; `:w` is not needed first. `:@` alone closes the
  file and shows the status.
* **When the cache cannot be written:** if the drive reports an error, for
  example "72, disk full", `:@` refuses and the file stays open, because
  closing it would lose what is not yet on the disk.
* **After a reset:** after `@uj` or `@ui` the drive does not answer while it
  resets. vi64 asks again for up to 5 seconds before it shows "device not
  present".
* **Speed:** reopening reads the header, the whole index (one record per 20
  lines) and the visible lines, about 280 records for a 5,000-line file.
  With an REU, lines are read from the disk again the first time you visit
  them.

## REU (RAM Expansion Unit)

At start vi64 looks for a Commodore REU (1700, 1764, 1750) or a compatible
REU of up to 16 MB, and measures its size from the banks that answer. The start screen says what it found, e.g.
`reu 512k: 256k read + 256k write`. REUs under 128 KB are not used.

* **Half is a read cache.** Every record that is read from the drive or
  written is kept in the REU, one 256-byte slot per record. Lines you have
  seen come back from the REU instead of the drive. A 512 KB REU holds 1,024
  records (a line of up to 40 characters is one record), a 2 MB REU 4,096.
* **Half is a write cache.** Every record write goes into the REU instead of
  the drive, so commands no longer wait for the disk. A queue in the REU
  remembers the order the records changed in.
* **Write-behind:** after 2 seconds without a key press, vi64 writes the
  waiting records to the REL file one at a time, oldest first. Before each
  record it checks the keyboard buffer: a key waiting there, even one typed
  while the drive was busy, stops it at once. It carries on at the next
  2-second pause.
* **Top bar:** `reu n` shows the free slots in the write cache. It starts at
  the full number: 192 for 128 KB, 960 for 512 KB, 4,032 for 2 MB, 8,128
  for 4 MB, and 8,192 for 8 MB and up, where the queue is the limit. It goes down as
  changes reach the cache and back up as the write-behind writes them to
  the disk. It drops when a changed line is stored (when you leave insert
  mode or the line), not with every key. One change can take several slots:
  adding or deleting a line also rewrites the line-order records after it.
  At 0 the cache is full, and each further change waits for a disk write,
  as without an REU.
* **Command mode flushes:** typing `:` writes everything to the disk before
  the command line opens, as without an REU (see "Everything at once").
* **Order on disk:** the header is marked unclean before the first waiting
  record is written, and clean only after the last. A record that shares
  its write slot with another waiting record is written straight away.
* **The REU is taken over:** anything in it, such as a RAM disk, is
  overwritten.
* **Without an REU** the line cache is the write buffer: see "Flushing
  without an REU" above.

The REU driver sits directly in front of the line cache, at $5A00. Without
an REU vi64 never calls it, and its 7 pages are used as cache slots, so the
stock machine keeps 23 lines. With an REU the C64 keeps 16 and the REU
serves the rest.

### Record layout (record length 45)

Record 1 is the header. Every other record is taken when it is needed,
from the end of the file or from the list of records given back, and holds
a piece of a chain, like a disk sector:

| Bytes | Contents |
|---|---|
| 0 | flags |
| 1–2 | the record before it in its chain (0: none) |
| 3–4 | the record after it in its chain (0: none) |
| 5–44 | 40 bytes of data |

| Chain | Contents |
|---|---|
| Header (record 1) | magic `VI64`, version, line count, next new record, number of free records, first record of the index chain, first record of the free-list chain, clean flag, modified flag, cursor and window, SEQ name |
| A line | up to 6 records of 40 characters. Flags: bits 0–5 the characters in the record, bit 6 set on every record after the first, bit 7 (first record only) *no CR follows this line* |
| Line index | up to 20 two-byte entries per record, in line order. An entry is the line's first record, with bit 15 set when the line has more than one. Flags: $C0 + the number of entries |
| Free list | the records given back, 20 per record (the last may hold fewer). Flags: $C0 + the number of entries |

No line record has both bits 6 and 7 set, so the flags tell index and free
list records from lines. Their record numbers, and how many lines each
index record holds, are kept in RAM, so any of their records can be
rewritten on its own.

Each index record holds its own share of the lines, so adding or deleting
a line rewrites only the index record that holds it. A record that would
hold more than 20 is split in two (or into records of 20 and two halves for
a big paste); one that empties is given back; two neighbours that fit into
one are joined. Records are therefore mostly 10 to 20 lines full, and a
cache built afresh has them full. Quitting (`:q`, `:q!`, `:wq`, `ZZ`, `ZQ`)
packs the index into full records again when editing has left it with more
than an eighth more records than packed (the status line says "packing the
index..."), so the next open reads about as few index records as a fresh
cache. Packing rewrites only the records from the first one whose lines
change on; a few spare records are left alone, as packing them away could
cost many writes for little gain. Should the list of index records in RAM
fill up while editing, vi64 packs the index then too.

Because lines are found through the index, inserting or deleting lines never
moves records on disk. A changed line is written to fresh records while the
old ones are kept for undo. Free records are reused.

## Keys

← (back arrow) is ESC. The cursor keys move in every mode. ↑ stands in for
`^` and £ for `~`, because the C64 has neither key.

**Moving:** `h j k l` / cursor keys / SPACE / DEL, `w b e W B E`, `0` / HOME,
↑ (first non-blank), `$`, `G gg nG :n :$`, `H M L`, `+ - RETURN`,
`f F t T ; ,`, `/text ?text n N * #`, and CTRL with `F B D U E Y` to scroll.
Counts work everywhere (`5j`, `3w`, `d2w`, `2d3w`).

**Editing:** `i a I A o O R`, `x X D C s S Y`, `d c y` + any motion,
`dd cc yy`, `r` (including `r` RETURN), `£` (toggle case), `J`, `p P`
(by line and by character), `u` / CTRL+R (undo / redo), `.` (repeat; `3.`
repeats with a new count), `ZZ`, `ZQ`, CTRL+G (file info), CTRL+L (redraw).
`3ifoo←` and `2obar←` repeat the inserted text.

**Ex commands:** `:w`, `:w other`, `:wq`, `:x`, `:q`, `:q!`, `:e!`,
`:e name`, `:e! name`, `:N`, `:$`, `:s/old/new/[g]`, `:%s/old/new/[g]`,
`:@cmd` (close the file, then send a disk command).
`:q` and `:e name` refuse with "no write since last change" when the buffer
is modified, like vim. `:e! name` switches anyway, and the current file's
edits stay in its own cache.

**Insert mode:** ← ends insert mode, DEL is backspace (at column 0 it joins
the line to the one above), RETURN splits the line, and the cursor keys
move (up/down start a new undo step).

## PETSCII

Every byte value can be stored. In insert mode, every key except ←, RETURN,
DEL, CTRL+V and the four cursor keys is stored exactly as typed. That covers
colour codes (CTRL/C= 1–8), RVS ON/OFF, CLR/HOME, INST, the F keys, C= and
SHIFT graphics, and SHIFT+RETURN. Control codes show as reversed characters,
as in quote mode. To store anything else:

* `CTRL+V` then a key stores that key as-is: ←, RETURN, DEL, a cursor key.
* `CTRL+V 065` stores byte 65 (decimal).
* `CTRL+V x41` stores byte $41.

C=+SHIFT still switches the character set, so PETSCII graphics can be
viewed in the upper-case/graphics set.

Lines longer than 240 bytes, which are common in PETSCII art files with few
CRs, are split into screen lines of up to 240 bytes that are joined without
a CR. A file
that does not end in CR is written back without one. `:w` reproduces the
original bytes exactly. The status line shows `j` when the cursor line
continues into the next one without a CR.

## Screen

The top row is a reversed bar. On the left it shows the free blocks on the
disk, as in `664 free`, then the file name. On the right it shows `ram nn%`;
with an REU, `reu n` (free slots in the write cache) comes before it. When
the bar is full, the end of the file name is cut.

The free blocks come from the drive's directory, the number on the
"blocks free" line. They are read when a file opens, after each `:w`, and
every 5 minutes by the C64's jiffy clock (`TI`). The 5-minute read waits,
like the REU write-behind, for 2 seconds without a key and an empty keyboard
buffer, so it does not hold up typing. It also reads the right partition, because it uses the same drive or
partition prefix as the file (`$0:` for `0:name`). The read opens `$:` plus
a name no file has (CHR$(1)), so the drive sends only the header line and
the count, without the file list. `? free` means the drive did not answer
the last read; the editor tries again 5 minutes later.

`nn` is the share of the line index in use: lines in the file ÷ 11,380,
rounded up. The index is the part of RAM that grows with the file; the
record cache, yank register and undo list have fixed sizes. At 100% no more
lines can be added.

Rows 1–23 show the text. The bottom row shows a message, or
`-- insert --` / `-- replace --`, and on the right the ruler `line,col`,
with `+` beside it when the buffer has changed since the last `:w`.

Left of the ruler, `11379 left` counts down the lines you can still add
before the line index is full (11,380 lines). It counts screen lines: a file
line longer than 240 bytes takes two or more. A long message hides it until
the next key. Together with the free blocks in the top bar it tells you when
you are running out of room. The lines left run out when the file is too
long. The free blocks run out when the disk or partition is too small for
the file and its cache.

## How big a file you can edit

On small disks the space runs out first; on a CMD native partition the
11,380-line limit comes first. The cache takes 45 bytes for every 40
characters of a line (at least 45 per line) and 45 more per 20 lines for the
index, so it is about as big as the text for 40- to 80-character lines, and
bigger for short lines.

| Drive or partition | 40-char lines | 80-char lines | 240-char lines |
|---|---|---|---|
| 1541 / D64 / 1541 partition (664 blocks) | 1,294 lines, 52 KB | 659 lines, 52 KB | 222 lines, 52 KB |
| 1571 / D71 / 1571 partition (1,328 blocks) | 2,595 lines, 104 KB | 1,320 lines, 104 KB | 444 lines, 104 KB |
| 1581 / D81 / 1581 partition (3,160 blocks) | 6,188 lines, 248 KB | 3,145 lines, 249 KB | 1,060 lines, 249 KB |
| CMD native partition | 11,380 lines, 456 KB | 11,380 lines, 900 KB | 11,380 lines, 2.7 MB |

The figures are the most that fits on an empty disk or partition holding
only the SEQ file, its cache and room for a second copy of the SEQ file
(`:w` writes the new file before the drive deletes the old one). Leave some
blocks to spare.

* **CMD native partition:** a full 11,380-line file needs about 1.5 MB for
  40-character lines, 2.9 MB for 80-character lines and 8.6 MB for
  240-character lines.
* **1571:** 1571-format drives cap a REL file at 720 data blocks, about
  4,000 records; the caches above stay well under that.
* **Big changes need room:** a change to many lines keeps the old copy of
  each line for undo (up to 512 lines) until the next change. On a nearly
  full disk a big `:%s` can run out of room even though the file fits.
* **An REU** changes the speed, not these figures.

## The splash screen

SLICE, SPLICE, SPELL, DICT and CONV look for the file `SPLASH` on the drive
they were loaded from as they start. If it is there, they show it for three
seconds, or until a key is pressed (the key is not passed on), then put the
screen and its colours back and start as usual. Without the file they start
at once.

* **What it is:** a picture of 40 × 25 characters with a character set of
  its own (at most 255 different characters, one colour each besides the
  background). The release's `SPLASH` is PRD Labs' logo: 231 characters,
  2,752 bytes, 11 blocks.
* **Your own:** `tools/mksplash.py picture.png splash.prg` makes one from a
  320 × 200 PNG in the C64's colours with one colour besides the background
  in each 8 × 8 cell, and describes the file's layout. Copy it to the disk
  as `SPLASH`, or delete `SPLASH` to start without one. A file that is not
  a SPLASH file, or does not fit the screen, is not shown.
* **Memory:** the file is loaded to $8000, the picture is put together at
  $C000–$CFFF (bank 3 of the video chip) and in colour memory. Nothing of
  the tools is there yet when they start, so they keep all their memory.
* **Trademark:** the logo is not under the GPL (see `TRADEMARKS.md`). The
  code that shows it is, and shows any `SPLASH` file. The build makes
  `SPLASH` from `brand/splash.png` only if that file is there.

## Slice and splice

Two small programs on the disk cut a big SEQ file into parts and join the
parts back together. Use them to edit a file that is too long for vi64
(11,380 lines) or too big for the disk's cache space, one part at a time.

```
LOAD"SLICE",12
RUN
file to slice: notes
parts on:                (RETURN: next to the file)
lines per part: 300
```

* **SLICE** cuts `NOTES` into `NOTES01`, `NOTES02` … with the number of
  lines you ask for (1–65,535). The last part gets what is left. Each part
  is listed with its line count as it is written, then the totals.
* **SPLICE** asks for `file to make:` and joins `NOTES01`, `NOTES02` … in
  order, up to the first number that is missing, into `NOTES`. If a later
  part exists after a gap, it says which ones it left out.
* **Names** work as in vi64: the drive the program was loaded from,
  `3:notes`, `//dir/:notes`, `#9 notes`, `#9` alone to switch drives. An
  empty line or ← returns to BASIC.
* **Disk commands at the prompts**, to go where the files are: as at
  vi64's file prompt, `@cmd` sends a command to the drive in use, exactly
  as typed, and shows its answer: `@cd//letters`, `@cp3`, `@md:dict`,
  `@s:old`. `@` alone shows the drive's status, and `@$` lists the
  directory (`@$*.vr`, `@$//dict/:*`; RUN/STOP stops a long one), as with
  the DOS wedge. After `@cd` or `@cp` the next name is looked up in the
  new folder or partition. `#9` alone switches to drive 9, and
  `#9 @cd//letters` does both at once. This works at every prompt that
  asks for a file or a place: `file to slice:`, `file to make:` and
  `parts on:` (where a command goes to the file's drive, unless `#9` comes
  first), and SPELL's `file to check:` and `dictionary:`.
* **Parts on another drive:** the second question, `parts on:`, says where
  the parts are (SLICE writes them there, SPLICE reads them from there).
  The whole file stays where the first answer put it.

  | `parts on:` | Parts |
  |---|---|
  | RETURN | next to the file, same name |
  | `#9` | drive 9, its current partition |
  | `3:` or `//dir/:` | same drive, that partition or path |
  | `#9 3:` | drive 9, partition 3 |
  | `ch`, `#9 ch`, `#9 3:ch` | named `CH01`, `CH02` … instead |

  The file's name can have up to 16 characters; the parts' name up to 14,
  so that the parts fit in 16. A file of 15 or 16 characters therefore
  needs a parts name. Each drive gets its own command channel, so drive
  errors are read from the right drive. SLICE refuses parts that would
  include the file itself (`ch01` cut into parts named `ch`, in the same
  place).
* **Exact copies:** SLICE copies the bytes unchanged and cuts right after
  every Nth RETURN, so `SPLICE` gives back the same file byte for byte, a
  missing RETURN at the end included. The one change SPLICE makes: a part
  other than the last that does not end with RETURN gets one, so its last
  line does not run into the next part's first line.
* **At most 99 parts.** When a file could need more (it has more bytes than
  99 × N), SLICE first reads it once to count the lines. If 99 parts are
  not enough it says so and asks again, with the smallest N that fits.
* **Old parts:** if parts of that name already exist, SLICE lists them and
  asks `go on (y/n)?`. They are replaced (`@:`), and old parts above the
  new last one are deleted, so SPLICE never joins a stale part later.
  Check the list: a file of your own that happens to be called `NOTES07` is
  on it too.
* **Replacing the file:** if `NOTES` exists, SPLICE asks first. It writes to
  `splice.tmp`, next to `NOTES` (so on the file's drive and partition, not
  the parts'), and only at the end scratches the old `NOTES` and renames
  `splice.tmp` to `NOTES`. RUN/STOP, a read error or a full disk deletes
  `splice.tmp` and leaves `NOTES` as it was.
* **vi64 caches:** both programs look for vi64 caches (`NAME.vr`, or the
  hashed name for long names) of the files they will read, replace or
  delete, each next to its file, so on both drives. A cache with unsaved edits, or one that was not closed cleanly,
  stops the program before it writes anything and names the file: open it
  in vi64 and `:w` to keep the edits or `:e!` to drop them. A clean cache of
  a file that is replaced or deleted is scratched too, so vi64 builds a
  fresh one from the new text instead of showing the old one. A REL file
  with a cache name that is not a vi64 cache is left alone.
* **RUN/STOP** is checked every 256 bytes. SLICE then deletes the part it
  was writing and says the parts are incomplete; run it again.
* **Drive channels:** at most the command channel and two SEQ files are
  open on a drive at a time, and a REL file only on its own, so a 1541 is
  fine. With two drives, each has its command channel and one SEQ file.
* **Speed:** the data goes through a 31.25 KB buffer; time goes to the serial
  bus, about as long as copying the file.
* **Small disks:** a cache stays on the disk after you quit. When you have
  finished with a part, `:w`, then `:@s:notes01.vr` frees its blocks.

## Spell and dict

Two more programs on the disk check spelling against a dictionary that you
build up yourself. **SPELL** checks a file in its vi64 cache and puts your
corrections into the cache, where vi64 shows them as unsaved edits.
**DICT** shows the dictionary a letter at a time, and adds, changes and
removes words.

```
LOAD"SPELL",12
RUN
dictionary: #10 //dict/:
file to check: notes
```

### The dictionary

* **A folder of letters.** The dictionary is a folder (or a disk, or a
  partition) of SEQ files named `a` to `z`, one word to a line, in small
  letters. It starts empty. Make the folder with your drive's command, for
  example `@md:dict` at the `dictionary:` prompt on an SD2IEC or CMD
  drive, then answer `//dict/:`. Disk commands work at SPELL's and DICT's
  prompts as at SLICE's (see "Slice and splice"); at `dictionary:` they go
  to the drive of the place offered (delete it with DEL first), or to
  `#n` typed before the `@`.
* **Its place is remembered.** The first question, `dictionary:`, takes a
  place as SLICE's `parts on:` does: `#10`, `#10 //dict/:`, `#9 3:`,
  `3//path/dict/:` (partition 3, folder /path/dict), or `//dict/:` on the
  program's drive (an empty answer: the program's drive, no path). Here
  the `:` that ends a place may be left out: `3//path/dict/` or
  `3//path/dict` is taken as `3//path/dict/:`, and `3` as `3:`. The place is kept in the RAM under the KERNAL ROM ($FF00), which
  vi64, SLICE, SPLICE and BASIC leave alone, until the C64 is switched off.
  The next run of either program offers it: RETURN takes it, or edit it. So
  the dictionary stays put while the files you check are anywhere
  (`file to check: #9 3:letter`).
* **Words** are letters and apostrophes (`don't`), starting with a letter,
  up to 31 characters. Case does not matter: `The` and `THE` match `the`.
  Words with digits (`c64`), of one letter, or longer than 31 characters
  are not checked; hyphens and other characters separate words.
* **Order.** SPELL adds words at the end of a letter's file. DICT puts a
  letter in order, in small letters and without doubles or empty lines,
  when it shows it, and writes it back that way. Checking does not need
  the order.

### SPELL

SPELL works on the file's vi64 cache (`NAME.vr`), not the SEQ file, so it
checks the text as it is in vi64, unsaved edits included. Open the file in
vi64 and quit with `:q` first. SPELL refuses a file without a cache, a
cache that vi64 did not close cleanly, and another file's cache.

It reads every line, collects the different words, looks them up, finds
close words in the dictionary for those it does not know, and then shows
each unknown word reversed in its line, with the line number and up to
four suggestions below it:

```
unknown: Teh
1 the
2 tea
3 ten
```

| Key | |
|---|---|
| `1`–`4` | change it here to that suggestion |
| SHIFT+`1`–`4` | change it to that suggestion, and every later one the same way without asking |
| RETURN, space | skip it here |
| `s` | skip it everywhere (for this run) |
| `a` | add it to the dictionary |
| SHIFT+`A` | add every unknown word, after asking: the quick way to fill an empty dictionary from a file you trust |
| `c` | change it here: the word is offered to edit, ← cancels |
| `r` | change it, and every later one the same way without asking |
| `q`, ←, RUN/STOP | stop; what was done so far is kept |

* **Suggestions** are dictionary words one or two edits away: a letter put
  in, taken out or changed, or two neighbouring letters swapped
  (`recieve` → `receive`, `acomodate` → `accommodate`). Words of up to
  four letters get only words one edit away, so that short words are not
  offered far-fetched ones. The nearest come first: a swap, then one
  other edit, then two edits; among equals, in dictionary order. They come
  from the letter the word starts with, and the letter of its second
  character, so that `hte` finds `the`; a word that starts with the
  wrong letter (`kat`) gets none. A suggestion takes the word's capitals:
  `Teh` becomes `The`, `TEH` becomes `THE`.
* **Corrections go into the cache** as vi64 would write them: a line that
  needs another record takes one from the end of the REL file, records a
  line no longer needs go onto the cache's free list, and the line index
  is updated when a line comes to need more than one record or no longer
  does. vi64 then opens the file with `[modified]`: `:w` saves the
  corrections to the file, `:e!` throws them away (with any other unsaved
  edits). A change cannot make a line longer than 240 characters.
* **Power cuts.** The cache's header is marked unclean before the first
  change and clean at the end, so a cut in between shows as
  `[unclean cache]` in vi64, as a cut while vi64 writes does.
* **Words added** are written to their letters' files at the end of each
  round and when you stop; a letter gets a file if it has none.
* **Rounds.** The file's different words go into a table of 31 KB, about
  1,700 words; the suggestions go into what the table leaves free. A file
  with more words is checked in rounds of letters (a to m, then n to z,
  for example), reading the file again for each round. If one letter alone
  has more different words than fit, those that do not fit are not
  checked, and the summary says how many. If the suggestions fill the
  room, the words that got none just show none.
* **Speed.** SPELL reads every line once to collect its words, and again
  from the first to the last line that holds an unknown word: one record
  read per 40 characters each time. Without an REU, each letter's file
  that holds a word of the file is read once per round, through a 2.8 KB
  window; each word that passes is looked up in the table. The letters of
  the unknown words are read once more for the suggestions, and each of
  their words is compared with the unknown words of that letter (a quick
  test of the letters the two have rules out most pairs before the edits
  are counted). In the simulator with an REU, a letter of 5,000 words took
  about 9 seconds to check and about a second more for each unknown word
  in it; a dictionary you build up yourself has much smaller letters.
* **The summary** at the end gives the lines, the words changed, added and
  skipped, and how to keep the changes.

### DICT

```
LOAD"DICT",12
RUN
dictionary: #10 //dict/:
letter: s
```

DICT shows the letter's words in order, 21 to a screen, with the one at the
cursor reversed:

| Key | |
|---|---|
| CRSR up, down | the word before or after |
| `+`, `-` | a screen on or back |
| HOME | the first word |
| `/` | find the first word that starts with what you type (in its letter) |
| `a` | add a word: it goes to its own letter, and DICT moves there |
| `c` | change the word at the cursor |
| `d` | remove the word at the cursor (after `y/n`) |
| `l` | another letter |
| `q`, ←, RUN/STOP | quit |

A changed letter is written when you choose another letter and when you
quit: to `dict.tmp` next to it, which then replaces it (a letter with no
words left loses its file). If the drive refuses, the message says why and
DICT carries on. DICT shows a letter of up to 4,096 words and 32 KB; a
bigger one is refused, but SPELL still checks against it.

### With an REU

Both programs keep the letters they read in the REU, so the next run reads
them from there instead of the drive. A 512 KB REU holds a dictionary of
about 50,000 words.

* A letter whose file has changed size since it was copied (another program
  changed it) is read from the disk again, and so is a letter SPELL added
  words to.
* vi64 uses the whole REU for itself: after vi64 has run, the next run of
  SPELL or DICT reads the dictionary from the disk again. (vi64 clears the
  two bytes that mark the copy whenever it sets the REU up.)
* Another dictionary place starts the copy afresh; when the REU is full,
  the copy is emptied and fills again with the letters used next.

### Drives

SPELL never has the cache's REL file and a SEQ file open at the same time
(a 1541 cannot), so the dictionary can be on the same drive as the file.
With two drives, each gets its own command channel. Both programs use the
memory from $0801 to $CFFF, with the BASIC ROM switched out while they run.

## Conv

**CONV** converts a text file from one format to another. Each file's
format is chosen from a menu: a tree of systems, PETSCII first and the
others by maker or system in alphabetical order. `#` marks a format and
`!` a system with more than one, which opens below it (`##`). A system
can hold another: the Amiga is inside Commodore (`!!`, its formats `###`).
The system settles what a format would otherwise ask, such as the line ends
to write.

| Menu | Its formats | Read from | Written as |
|---|---|---|---|
| `# petscii (cbm ascii)` | as vi64 keeps text | any file, as it is | SEQ, as it is |
| `! Acorn` | `bbc micro (beeb)`, `risc os (arthur)` | ASCII; the BBC's $60 or RISC OS's Latin-1 $A3 is the pound sign | SEQ: CR (BBC) or LF (RISC OS), the pound sign where each has it |
| `! Apple` | `apple ii dos 3.3`, `apple ii prodos (prodos 8)`, `macintosh (mac)` | ASCII with bit 7 set or clear (the Mac: ASCII) | SEQ: CR, bit 7 set (DOS 3.3) or clear |
| `# atari (atascii)` | the 8-bit's | EOL ($9B) ends a line | SEQ, with EOL |
| `! Commodore` | `speedscript`, `geowrite`, `c64 screen (commodore 64)`, `vic-20 screen (vc-20, vic-1001)`, `80 column screen (pet, c128 vdc)` | SpeedScript's PRG files; a geoWrite document on a GEOS disk, or a CVT file; screen codes, with colour memory if it is there | a PRG file of at most 44,543 characters; a CVT file for Convert 2.5; a PRG file at the screen's address, colour memory if you ask |
| `!! Amiga` (in Commodore) | `plain text (latin-1)`, `iff ftxt (formatted text)` | ASCII with Latin-1's $A3 as the pound sign; the text of an IFF FTXT file's CHRS chunks | SEQ: LF, Latin-1's pound sign; an IFF FTXT file with one CHRS chunk |
| `# cp/m` | | ASCII up to the first ^Z | SEQ: CR LF, ^Z, padded to 128-byte records |
| `# dec (digital)` | | ASCII | SEQ: CR LF |
| `! IBM` | `pc (ms-dos, pc-dos)`, `ebcdic lines (cp037)`, `ebcdic cards (punched cards)` | ASCII; EBCDIC (code page 037) | SEQ: CR LF; NL; 80-byte cards |
| `! Sinclair` | `zx81 (timex sinclair 1000)`, `zx80`, `spectrum (zx spectrum)`, `tasword (tasword two)` | their characters and keywords | SEQ in the same |
| `! Teletype` | Baudot: `ita2 (baudot-murray)`, `us tty` | one 5-bit code to a byte | SEQ, one code to a byte |
| `# unix` | | ASCII | SEQ: LF |

ASCII is read with any line ends (CR, LF, CR LF, or LF CR as the BBC
spools text), whichever system you name.

The menu opens below the file's name with the bar on the first line:

```
from file: letter.txt
# petscii (cbm ascii)          (the bar)
! Acorn
! Apple
# atari (atascii)
! Commodore
# cp/m
# dec (digital)
! IBM
! Sinclair
! Teletype
# unix
```

CRSR DOWN and UP move the bar (round from the last line to the first), a
letter moves it to the next line that starts with it, and RETURN or CRSR
RIGHT chooses: a format, or a system, which opens. CRSR LEFT or ← closes
the open system; with none open, they go back to the file's question, as
RUN/STOP does. When a format is chosen, the menu gives way to its path:

```
LOAD"CONV",12
RUN
from file: letter.txt
! IBM
## pc (ms-dos, pc-dos)
to file: letter
# petscii (cbm ascii)
converting...
made letter
42 lines, 1871 bytes
```

* **Names** work as in the other tools: `#9 name`, `3:name`,
  `//dir/:name`, and disk commands (`@cd//letters`, `@$`) at both prompts.
  A target named without a drive or place goes next to the source. The
  source can be of any file type (SEQ, PRG, USR). After each file CONV
  asks for the next; an empty line or ← at `from file:` returns to BASIC,
  and ← at the other questions goes back one.
* **Safe replacing.** CONV writes `conv.tmp` next to the target and renames
  it at the end, so RUN/STOP, a read error or a full disk leaves the target
  as it was. It asks before replacing a file, and checks vi64 caches as
  SLICE and SPLICE do: unsaved edits in the source or the target stop it,
  and the target's clean cache is deleted with the old file. Converting a
  file onto itself works.
* **Through PETSCII.** Every conversion goes through PETSCII, so `a` to `e`
  is ASCII read, then EBCDIC written. Letters keep their case; the pound
  sign, ↑ and ← stand for `\`, `^` and `_` (← is read back as the low-line
  graphic). The ASCII characters the C64 has no key for get graphics that
  stand in for them, both ways, so ASCII text survives a trip through
  vi64 unchanged:

  | ASCII | `_` | `` ` `` | `{` | `\|` | `}` | `~` |
  |---|---|---|---|---|---|---|
  | PETSCII | $A4 (low line) | $C0 (─) | $DB (┼) | $DD (│) | $DC | $DE |

  Other graphics become `?`; colour, cursor and reverse codes are dropped.
* **ASCII** is read with CR, LF, CR LF or LF CR line ends (mixed is fine:
  CR LF CR LF is two line ends, and so is LF CR LF CR), TAB goes to the
  next column that is a multiple of 8, and bytes from $80 up (UTF-8,
  Latin-1) give one `?` per character. The system decides how it is
  written: CR LF for an IBM PC and DEC, LF for Unix, RISC OS and the
  Amiga, CR for a Macintosh and the BBC Micro.
* **Acorn.** The BBC Micro has no grave accent: its $60 is the pound sign,
  so a BBC file's $60 is read as £ and PETSCII's £ is written there (the
  stand-in for `` ` `` is written as `?`). RISC OS is Latin-1: $A3 is the
  pound sign, $A0 a blank, the other characters from $80 up `?`. Both have
  the backslash too, which becomes £ like every ASCII backslash, so a
  backslash comes back as £.
* **Amiga** (in Commodore). Its plain text is ASCII with LF and Latin-1
  for the rest, as RISC OS's: $A3 is the pound sign, $A0 a blank, the
  other characters from $80 up `?`. An IFF FTXT file (formatted text,
  as the Amiga's clipboard and some of its programs pass text on) is a
  `FORM` of type `FTXT` holding chunks: its text is in the `CHRS` chunks, read
  one after another, and the others (`FONS` for the fonts, pictures, any
  other) are skipped. In the text, LF ends a line; the ANSI sequences that
  set its style (ESC or CSI, $9B, with their numbers: `CSI 1m` for bold)
  are dropped, and so are the strings DCS, OSC, PM and APC start (to ST),
  the other controls, and CR; SS2 or SS3 and the character after them
  give `?`, and the rest is Latin-1, as above. CONV writes a `FORM` with
  one `CHRS` chunk and LF line ends, padded to an even length as IFF asks
  (it counts the text in a first pass, to put the length in front of it).
  A file that does not start with `FORM` and `FTXT` is not read: CONV says
  so and makes nothing.
* **Baudot** (Teletype) is ITA2 or US TTY. They differ on four figures:
  ITA2 has `'` on S and `+` on Z (WRU on D and the bell on J are dropped);
  US TTY has `$` on D, `'` on J and `"` on Z (the bell on S is dropped). Both
  have `!`, `&` and `#` on F, G and H. LF ends a line when reading (CR and
  NUL are skipped); lines are written with CR LF, and the file starts with
  LTRS. Baudot has capitals only; what it lacks is written as `?`.
* **EBCDIC** (IBM) is lines or 80-byte cards. Lines end with NL ($15);
  LF, CR and CR LF are read too. Cards are read one line to a card without
  the blanks at its end, and written with each line padded to 80 (a longer
  line goes on in the next card). Characters code page 037 has and ASCII
  has not, such as ¢ and ¬, become `?`.
* **SpeedScript** keeps screen codes. Its format commands (reversed in
  SpeedScript) are read as reversed text, between RVS ON and RVS OFF, and
  written back the same way, so `[l]10[r]70` survives a trip through vi64.
  The file is written with load address $2100, as SpeedScript 3.2 saves
  it; SpeedScript loads text at the cursor anyway. A text of more than
  44,543 characters (SpeedScript 3.2's $2100–$CEFF) does not fit: CONV stops,
  says so and leaves nothing behind.
* **CP/M** text is read up to the first ^Z (the rest is padding), with bit
  7 cleared, as WordStar sets it on some characters (its dot commands stay
  as text). It is written with CR LF, then ^Z, padded with ^Z to a whole
  128-byte record, as CP/M keeps files. (A C128 in CP/M mode keeps its
  files on CP/M disks; this is the format a transfer program such as Kermit
  or Big Blue Reader moves.)
* **ATASCII** (Atari 8-bit): EOL ($9B) ends a line and $7F is a TAB. Bit 7
  is inverse video, read as reversed PETSCII (RVS ON … RVS OFF) and written
  back as inverse video. Atari's graphics (card suits, box drawing) are
  read as `?`, its screen and tab controls are dropped, and the characters
  ATASCII lacks (`` ` `` `{` `}` `~`) are written as `?`.
* **Apple II** text is read with bit 7 cleared, so files from DOS 3.3 (bit
  7 set on every byte) and ProDOS (clear) both work; written, DOS 3.3's
  has bit 7 set and ProDOS's clear. Lines end with CR. The Macintosh's is
  ASCII with CR.
* **Screen dumps** are a screen's memory saved to a file: its screen
  codes, row after row, and colour memory after them if that was saved
  too. Commodore has the C64's (40 × 25, $0400), the VIC-20's (22 × 23,
  $1E00) and one of 80 columns (80 × 25): the PET's screen ($8000)
  or the C128's VDC, whose attribute memory holds RGBI colours, reverse
  and the character set. A dump is read whatever its load address: a
  file two bytes longer
  than one of the sizes a dump has (the screen, its whole 1K, either with
  colour memory after it) has one. Rows lose their blanks at the end and
  blank rows at the bottom go; reversed characters are read as RVS ON …
  RVS OFF, and a colour that changes (on a character that is not a blank)
  as its colour code. VIC-20 colours are 0–7 (bit 3 is its multicolour
  flag); VDC colours are turned into the C64's with the C128 KERNAL's own
  table. Writing also asks `colour memory too (y/n)?`. The
  text is printed on an empty screen as the C64 prints it: RETURN goes to
  the next row (but only ends a row that has just filled up), and RVS,
  colour codes, the cursor keys, HOME and CLR work; text without colour
  codes is light blue on a C64, blue on a VIC-20, white on a C128 (whose
  attributes also select the lower-case set, as vi64 shows text). Colours
  the VIC-20 cannot give text become the nearest of its eight. The file is
  a PRG file at the screen's address, the screen codes and then colour
  memory. Text that runs past the bottom of the screen is too long: CONV
  stops, says so and leaves nothing behind.
* **Sinclair** has the ZX81, the ZX80, the Spectrum and Tasword. The
  ZX81's and the ZX80's characters (capitals, digits, some punctuation, the
  block graphics, each also in inverse video) are not ASCII, and the two
  differ; NEWLINE (118) ends a line. Inverse video is read as reversed
  text and written back as inverse video; the block graphics are
  PETSCII's quarter blocks, some reversed, and the greys PETSCII's
  checkerboards. The Spectrum's text is ASCII but for the pound sign ($60),
  ↑ and ©, with block graphics from $80 and RETURN (13); its colour
  controls come with numbers after them: INK becomes a colour code and
  INVERSE reverse, both ways, and PAPER, FLASH, BRIGHT, OVER, AT and TAB
  are skipped with their numbers. Keywords stored as one code (`PRINT`,
  `GOTO`, `SIN`) are read as their letters, with the blanks a listing
  shows around them. Text files only: a BASIC program's line numbers are
  not decoded, though the hidden 5 bytes of a number are skipped. Writing
  turns small letters into capitals for the ZX81 and ZX80, and writes
  `?` for what a machine lacks. A Tasword Two file is text in lines of 64
  characters without RETURNs: each is read as a line without its blanks at
  the end; written, a longer line goes on in the next, cut at its last
  blank, and the file can have 320 lines at most, as Tasword's.
* **geoWrite documents are read straight from a GEOS disk.** CONV opens the
  document (the drive gives its record index) and reads each page's blocks
  with the drive's `U1` command through a buffer channel, from the partition
  named before the file (`3:doc`, `3//dir/:doc`) or the current one. It only
  reads blocks, never writes them. This works on 1541, 1571 and 1581 disks,
  CMD native and emulation partitions, and disk images on an SD2IEC (not in
  its FAT folders, where GEOS files cannot be kept). CVT files
  (`PRG formatted GEOS file V1.0`, as Convert 2.5 makes them) are read too.
  Only the text is kept: fonts, styles, rulers and pictures go, a page
  break ends the line, TAB goes to the next multiple of 8. geoWrite 2.x and
  1.x documents are read.
* **geoWrite is written as a CVT file**, which Convert 2.5 turns into the
  document under GEOS. CONV does not write GEOS files itself: that would
  mean writing the disk's directory and blocks directly. The document is
  what geoWrite 2.1 makes for a new one: class `Write Image V2.0`, the
  regular page width, the system font (BSW 9), no tabs. Its GEOS name is
  the file's name without `.cvt` (`letter.cvt` becomes `letter`); its date
  is 1 January 1990 (CONV has no clock to read). Pages hold about 50 lines
  or 6,000 characters, and geoWrite lays them out again when it opens the
  document. geoWrite allows 61 pages: CONV checks that in a first pass,
  before it writes anything.
* **Modules.** CONV itself handles PETSCII. Every other format has two
  small files: `conv.r.NAME` reads it and `conv.w.NAME` writes it
  (`ascii`, `baudot`, `ebcdic`, `speedscr`, `geowrite`, `cpm`, `atascii`,
  `apple`, `screen`, `zx81` for the ZX81 and ZX80, `spectrum` for the
  Spectrum and Tasword, `iff` for IFF FTXT; the Amiga's plain text is
  `ascii`'s). CONV loads only the two a conversion needs, into their own
  areas, and keeps them there while the next conversion uses the same
  formats. Keep them with CONV: it looks on the drive it was loaded from,
  in the folder that was current when it started. When a module is not
  there (after `@cd` to your files, say), CONV says so and asks:

  ```
  conv.w.ascii not found on drive 8.
  conv's modules are on: //tools/:
  ```

  Answer with a drive and/or a place (`#9`, `//tools/:`, `#9 3:`); ← goes
  back to `from file:`. The answer is kept in the RAM under the KERNAL
  ($FF20) until the C64 is switched off, so the next run of CONV looks
  there at once. A module from another build of CONV is refused (`is not
  for this conv.`): each one carries two addresses of the CONV it was made
  for.
* **Speed and memory.** CONV is about 8 KB; the largest module is 1.4 KB.
  The source and the target go through buffers of 17.75 KB and 19.5 KB, so
  time goes to the serial bus. CONV uses the memory from $0801 to $CFFF,
  with the BASIC ROM switched out while it runs.

## Limits and differences from vim

* 11,380 lines and 240 bytes per screen line (longer file lines are split,
  see above).
* Undo is one level, as in vi: `u` undoes the last change and CTRL+R redoes
  it. A change that touches more than 512 lines cannot be undone.
* The yank register holds 6 KB. `dd` still works when the text does not
  fit, but nothing is kept in the register.
* There is no line wrap: long lines scroll sideways.
* Search and `:s` match literal text, case-sensitively. There are no
  regular expressions.
* There is no visual mode, no named registers, no marks, no macros and no
  `:set`.

## Speed

The CPU work per key is small. Time goes to the serial bus. Opening a file
the first time copies it into the cache, one record write per 40
characters. After that, opening reads only the header, the whole index (one
record per 20 lines, as quitting packs it) and the visible lines: about 280
records for a 5,000-line file. Moving onto lines that are not in the
23-line cache costs one record read per 40 characters; only the bytes up to
the end of the line are sent.

Without an REU, commands make no disk writes; they wait for the next pause.
Measured in the simulator on a 3,000-line file of 40-character lines:

| Command | Records written in the pause |
|---|---|
| `x`, `cw` | 4 |
| `o` + text + ← | 5–6 |
| `dd` (anywhere in the file) | 3 |
| `dd` four times, then a pause | 4 |

Before the index records held their own counts, `dd` near the top of that
file rewrote about 150 index records. JiffyDOS or a fast-bus setup still
helps a lot. RUN/STOP interrupts searches and `:%s`.

With a 512 KB REU, in the simulator on a 3,000-line file: `x`, `dd`, `p` and
`o…←` made no drive writes while you work, and returning to lines seen
before made no drive reads. The writes happen during the next pause. A bulk
change bigger than the write cache, such as `:%s` over 3,000 lines with
960 write slots, still writes the overflow at once. A 2 MB REU (4,032 slots)
queues all of it.

## Known issues

* **A full disk without an REU can lose lines.** When the drive refuses a
  write (disk or partition full, "72, disk full"), the error is shown and
  the changed lines go on waiting in the line cache; `:` tries again. But a
  waiting line that has to leave the 23-line cache (when you move to lines
  that are not in it) is lost if the drive refuses it then. Keep an eye on
  the free blocks in the top bar. With an REU this does not happen: the
  changes stay waiting in the REU until the drive takes them.
* **Not yet run on real hardware.** See "How it was tested". SPELL writes
  REL records outside vi64; try it first on a copy. CONV's block reads and
  its CVT files have not met a real drive or Convert 2.5 yet, and its
  screen dumps and Sinclair files are made from the machines' published
  character sets and memory maps, not checked on the machines.

## Memory map (BASIC ROM switched out while running)

| Address | Use |
|---|---|
| $0200–$024F | command line (BASIC's input buffer) |
| $02A7–$02FE, $033C–$03F9 | small buffers, saved zero page |
| $0801–$578A | program |
| $578B–$59B6 | variables |
| $5A00–$60FF | REU driver (7 pages); line cache when there is no REU |
| $6100–$70FF | line cache and write buffer (16 slots; 23 with $5A00–$60FF) |
| $7100–$72FF | line buffers |
| $7300–$74BD | small variables, record buffers, search patterns, the keys typed in insert mode |
| $7500–$CDE7 | line index (11,380 lines) |
| $CDE8–$CFF7 | message, drive-status, header and key buffers |
| $D000–$D3FF | undo list (RAM under the I/O chips) |
| $D400–$D99F | free record stack, 720 records (RAM under the I/O chips) |
| $D9A0–$DBDB | how many lines each index record holds (RAM under the I/O chips) |
| $E000–$F7FF | yank register (RAM under the KERNAL ROM) |
| $F800–$FCC7 | record numbers of the index and free-list chains (RAM under the KERNAL ROM) |
| $FF00–$FF1E | not used by vi64: the dictionary's place, kept for SPELL and DICT |
| $FF20–$FF3E | not used by vi64: the place of CONV's modules, kept for CONV |

The tables under the I/O chips and the KERNAL ROM are read and written with
both switched out and interrupts off, for short stretches (at most a few
milliseconds).

The program file is about 22 KB, because the REU driver is loaded straight to
$5A00. The space between the program and the driver holds the variables, and
is all zeros in the file.

RESTORE is ignored while editing. The machine state, the zero page, the
character set and the key-repeat setting are restored when you leave.

## How it was tested

There was no real C64 or emulator available, so the editor was checked in a
purpose-built simulator: a 6502 core with the `$01` memory banking (BASIC
ROM, KERNAL ROM and I/O), the KERNAL calls the editor uses, a CBM-DOS model
with SEQ files, REL files (P command, record padding, EOI at the last
non-zero byte, file extension), `@:` replace, append, scratch, rename,
folders as on an SD2IEC or CMD drive (`//dict/:name`, a current folder,
`CD` and `MD`), drive reset and
directory listings (`$` on secondary address 0), and an REU (REC registers,
stash and fetch DMA, autoload, bank aliasing on small units).

* 100 scripted tests pass, and 34 more for SLICE and SPLICE (exact parts,
  every byte value, files over 32 KB, the 99-part limit, old parts, gaps,
  replacing, RUN/STOP, a full disk, vi64 caches made by vi64 itself in the
  same simulated drive, long hashed names included, and the parts on a
  second simulated drive, partition or name; disk commands at the prompts:
  sent as typed, the status, `@cd` into a folder and slicing a file there,
  `@md`, a directory listing stopped with RUN/STOP, `#9 @...`). The two main suites also pass unchanged with a
  128 KB, 512 KB and 2 MB REU attached.
* 37 tests for SPELL and DICT, on one simulated C64 so that the RAM and the
  REU carry over from run to run: corrections that make a line need more
  or fewer records (the cache's chains are checked after each, and vi64
  opens the result and saves it), the free list growing by a record,
  skipping and changing everywhere, adding every word, quitting midway,
  lines that would grow past 240 characters, refusals (no cache, unclean,
  another file's), the place kept in RAM across vi64 and SLICE, the
  dictionary on a second drive, a folder that is not there, rounds of
  letters (a test build with a 768-byte table), RUN/STOP, DICT's sorting,
  adding, changing, removing, finding and moving between letters, and the
  REU copy: used the second time, a letter changed on disk read again,
  everything read again after vi64, and a new place starting afresh; also
  a full disk while DICT writes a letter, and a write-protected cache.
  For suggestions: each kind of edit, the limit for short words, the
  ranking (a swap found last still shown first), taking one here and
  everywhere with the word's capitals, more unknown words than a batch,
  the REU, a full table, and 40 random typos whose suggestions must match
  the same rules worked out in Python (checked over 400 more typos, eight
  random dictionaries, while writing it). Disk commands: `@cd` to the file
  to check, and `@md` making the dictionary's folder.
* 8 tests for the splash screen: each tool shows it (the simulator notes at
  every jiffy what the video chip shows) for three seconds, a key ends it,
  each tool puts the video chip, the colours and the screen back and works
  as usual afterwards, it comes from the tool's drive, files that are not
  SPLASH files or do not fit are not shown, without the file the tools
  start at once and read the drive's "file not found", the picture comes
  out of `tools/mksplash.py` exactly as drawn, and vi64's copyright line
  shows P, R and D in colour, lighter where one is the background's.
* 31 tests for CONV compare what it writes, byte for byte, with the same
  conversions written in Python (`tools/convref.py`, which also makes
  CONV's character tables): every format to every other with each answer
  to the systems' questions (594 conversions), each reader's odd cases
  (mixed line ends with LF CR, TAB, UTF-8, the BBC's and RISC OS's pound
  signs, Baudot shifts and both variants, EBCDIC
  cards, SpeedScript format commands, CP/M's ^Z and record padding at
  every length around 128, ATASCII inverse video and controls, both Apple
  II kinds, screen dumps of every size with and without load addresses,
  VDC attributes, ZX81 and ZX80 keywords and graphics, Spectrum controls
  and their numbers, IFF FTXT's chunks, pad bytes and style sequences),
  screen dumps printed with wraps, cursor keys, HOME
  and CLR, Tasword lines cut at blanks, the limits of SpeedScript, a
  screen and Tasword, files larger than the
  buffers, and CVT files taken apart by a separate checker. Real geoWrite
  documents are laid out on the simulated disk's blocks (the simulator
  gained buffer channels and `U1`) and read in a partition, a folder and
  on a second drive; a looping chain and an unreadable block stop it
  cleanly. Also each system's line ends and pound sign, the menu (the bar,
  letters, opening and closing systems, the Amiga three deep, going back), replacing, vi64
  caches, the prompts and RUN/STOP, and the
  modules: only the ones a conversion needs are loaded (the simulator
  gained the KERNAL's LOAD), they stay while they are used, a missing one
  makes CONV ask where they are and keep the answer for the next run, and
  one made for another build is refused.
* Eighteen tests read the cache file itself after editing: every chain's
  links both ways, the flags and counts, no record used twice or both used
  and free, the index and free list chains growing and giving records back,
  index records splitting, joining and being packed when their list in RAM
  is full or on quitting, a broken chain making vi64 build the cache again, a disk that
  fills just as the index needs a record, and that the chains spell out the
  SEQ file. Others check the write-behind without an REU: no disk writes
  while you work, a key stopping the writes in a pause, and changed lines
  written when their cache slot is needed.
* Two tests check the 2-second pause: keys 1.9 s apart never start the
  write-behind, and a key typed during a disk read stops it before the next
  record.
* Ten tests cover disk commands: at the prompt and with `:@`, the cache
  complete and no file open when the command reaches the drive, a partition
  change, a drive reset, a drive that does not come back, and a cache that
  cannot be written.
* Ten tests cover the free-block count: the layout, the 5-minute timer
  (moving the jiffy clock on), waiting for a pause, midnight, `:w`, a drive
  that does not answer, and reads in the middle of insert mode and the `:`
  prompt.
* Over 130 randomized editing sessions pass, with and without an REU,
  including random pauses. They check the record bookkeeping and that
  quit and reopen gives back the identical buffer and cursor.
* The power-cut tests copy the simulated disk at random points (after a
  command, after a pause, in the middle of a pause's writes, with and
  without an REU) and check that a fresh machine opens it and finds the
  buffer of the last pause, marked unclean when the cut came mid-write.

It has **not** been run on real hardware yet. Try it first on a copy of a
file on a scratch partition. If your drive behaves differently, the most
likely places are reading a REL record right after the `P` command, and
creating the REL file. For the REU, the detection writes one byte into
every 64K bank and checks which ones read back. For the free blocks, a
drive that rejects the `$:` + CHR$(1) name, or has no free channel while the
REL file is open (possible on a 1541), shows `? free` and editing carries on
as normal.

## License

Copyright (C) 2026 PRD Labs.

vi64, SLICE, SPLICE, SPELL, DICT and CONV, and the build and test tools in this repository, are
free software: you can redistribute them and/or modify them under the terms
of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version (SPDX: `GPL-3.0-or-later`). They are distributed in the hope that they
will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty
of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See `COPYING` for the
full text.

### Trademarks

The PRD Labs name and logo are trademarks of PRD Labs, and they are kept
apart from the GPL code:

* The GPL grants no rights to them: every source file says so under its
  license notice, as an additional term that section 7(e) of the GPL allows.
* The logo is not in the programs. It is the splash screen, a data file
  (`SPLASH` on the disk, `release/splash.prg`), made from the pictures in
  `brand/`. Those files are not under the GPL; the programs run without them.
* `TRADEMARKS.md` says what you may do with them, such as pass them on
  unchanged with the release, and what needs PRD Labs' permission.

### Contributors keep their copyright

There is no copyright assignment and no contributor agreement. Each
contributor keeps the copyright on the code and text they contribute, and
licenses it to everyone under GPL-3.0-or-later, the same terms as the rest of
vi64. Add your own copyright line under PRD Labs' in the files you change.

A release of vi64 under any other license needs the consent of PRD Labs and
of every other contributor whose work is in that release (or their
contributions must first be taken out or rewritten). Later versions of the
GNU GPL are already allowed by the "or any later version" wording and need
no new consent.

### Passing it on

When you pass on `vi64.d64` or the PRG files, pass on `COPYING` and this
source with them (or say where the source can be had), as the license asks.
The quick reference on the disk (`VI64HELP`) ends with a short license
note, and vi64's start screen shows the copyright line. If you pass on a
changed version, see `TRADEMARKS.md` about the splash screen and the name.
