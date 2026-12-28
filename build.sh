#!/bin/sh
# vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE
# Copyright (C) 2026  PRD Labs
# SPDX-License-Identifier: GPL-3.0-or-later
# The PRD Labs name and logo are trademarks, not licensed under the GPL
# (an additional term under its section 7(e)): see TRADEMARKS.md.
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program (the file COPYING).  If not, see
# <https://www.gnu.org/licenses/>.

# builds out/vi64.asm (single file), out/vi64.prg, out/vi64help.seq, out/vi64.d64,
# and the companion tools out/slice.prg, out/splice.prg, out/spell.prg, out/dict.prg,
# out/conv.prg, and out/splash.prg (the splash screen, from brand/splash.png)

cd "$(dirname "$0")"
mkdir -p out
# the sources must keep the house rules (see DEV-README.txt)
python3 tools/asmlint.py src/*.asm src/tools/*.asm src/tools/conv/*.asm || { echo "asmlint: fix the sources first"; exit 1; }
python3 tools/asmfmt.py --check src/*.asm src/tools/*.asm src/tools/conv/*.asm || { echo "run tools/asmfmt.py on them"; exit 1; }
cat src/a_core.asm src/b_store.asm src/c_files.asm src/c2_reu.asm src/d_normal.asm src/e_ex.asm src/f_reu.asm > out/vi64.asm
python3 tools/acmelite.py out/vi64.asm out/vi64.prg out/vi64.sym || exit 1
python3 - <<'PY'
syms = dict(l.strip().split(' = ') for l in open('out/vi64.sym'))
v = lambda k: int(syms[k][1:], 16)
creg, tot, rp, ms = v('CACHE_AREA'), v('CACHE_AREA_SLOTS'), v('REU_CODE_PAGES'), v('MAX_SLOTS')
assert v('variables_end') <= creg
assert v('high_buffers') == v('INDEX_END') and v('high_buffers_end') <= 0xd000, "buffers past the index area"
assert v('low_variables_end') <= v('LINE_INDEX'), "variables past the free record stack area"
assert v('CHAIN_LISTS_END') <= v('CPU_NMI_VECTOR'), "the chains' record lists reach the CPU vectors"
assert v('UNDER_IO_END') <= 0xe000, "the tables under the I/O chips reach the KERNAL"
assert tot <= ms, "too many cache slots for the tag arrays"
assert tot >= 22, "line cache below 22 slots without REU (22 + LINE_BUF = 23 rows): %d" % tot
assert tot - rp >= 8, "record cache below 8 slots with REU"
print("buffers $%04x-$%04x" % (v('high_buffers'), v('high_buffers_end') - 1))
print("variables end $%04x; REU block $%04x-$%04x (%d pages); cache %d slots, %d with REU"
      % (v('variables_end'), creg, v('reu_code_end') - 1, rp, tot, tot - rp))
PY
python3 tools/mkhelp.py doc/vi64help.txt out/vi64help.seq
python3 tools/mkmanual.py doc/manual_src.txt out/vi64-manual.txt
# test build: write-behind queue of 64 entries (exercises a full queue)
sed 's/^QUEUE_SIZE = 8192 /QUEUE_SIZE = 64   /' out/vi64.asm | sed 's/^!to "vi64.prg"/!to "vi64_ring64.prg"/' > out/vi64_ring64.asm
python3 tools/acmelite.py out/vi64_ring64.asm out/vi64_ring64.prg out/vi64_ring64.sym > /dev/null || exit 1
# companion tools: SLICE and SPLICE
for t in slice splice; do
  cat src/tools/t_head.asm src/tools/$t.asm src/tools/t_common.asm > out/$t.asm
  python3 tools/acmelite.py out/$t.asm out/$t.prg out/$t.sym > out/$t.log || { cat out/$t.log; exit 1; }
  python3 - "$t" <<'PY'
import sys
t = sys.argv[1]
syms = dict(l.strip().split(' = ') for l in open('out/%s.sym' % t))
v = lambda k: int(syms[k][1:], 16)
assert v('vars_end') <= v('DATA_BUF'), "%s: variables run into the buffer" % t
print("%s: code $0801-$%04x, variables end $%04x" % (t, v('common_end') - 1, v('vars_end') - 1))
PY
done
# companion tools: SPELL and DICT (with the dictionary routines, t_dict.asm)
for t in spell dict; do
  [ -f src/tools/$t.asm ] || continue
  cat src/tools/t_head.asm src/tools/$t.asm src/tools/t_dict.asm src/tools/t_common.asm > out/$t.asm
  python3 tools/acmelite.py out/$t.asm out/$t.prg out/$t.sym > out/$t.log || { cat out/$t.log; exit 1; }
  python3 - "$t" <<'PY'
import sys
t = sys.argv[1]
syms = dict(l.strip().split(' = ') for l in open('out/%s.sym' % t))
v = lambda k: int(syms[k][1:], 16)
vi = dict(l.strip().split(' = ') for l in open('out/vi64.sym'))
assert int(vi['CHAIN_LISTS_END'][1:], 16) <= v('DICT_PLACE'), "vi64's chain lists reach the dictionary's place"
assert v('DICT_PLACE') + v('PB_SIZE') <= int(vi['CPU_NMI_VECTOR'][1:], 16), "the dictionary's place reaches the CPU vectors"
if t == 'spell':
    assert v('heap_start') >= v('program_vars_end'), "spell: variables run into the word table"
    assert v('HEAP_END') - v('heap_start') >= 0x6000, "spell: word table below 24 KB"
else:
    assert v('text_start') >= v('program_vars_end'), "dict: variables run into the word list"
print("%s: code $0801-$%04x, variables end $%04x" % (t, v('common_end') - 1, v('program_vars_end') - 1))
PY
done
# companion tool: CONV, its core (with its character tables, made by
# tools/convref.py) and a reader and a writer module for each format but
# PETSCII. A module is a section of src/tools/conv/NAME.asm ("common" and
# "reader" or "writer", as marked by ";@@" lines; NAME_tables.asm the same),
# assembled after the core's symbols into conv.r.NAME or conv.w.NAME.
CONV_MODULES="ascii baudot ebcdic speedscr geowrite cpm atascii apple screen zx81 spectrum iff"
python3 tools/convref.py --check src/tools || exit 1
cat src/tools/t_head.asm src/tools/conv.asm src/tools/conv_tables.asm src/tools/t_common.asm > out/conv.asm
python3 tools/acmelite.py out/conv.asm out/conv.prg out/conv.sym > out/conv.log || { cat out/conv.log; exit 1; }
sed 's/^\([A-Za-z_][A-Za-z0-9_]*\) = /\1 = /' out/conv.sym > out/conv_syms.asm
section() { awk -v want="$2" '/^;@@ /{sec=$2} sec==want' "$1"; }
for m in $CONV_MODULES; do
    for kind in reader writer; do
        k=$(echo $kind | cut -c1)
        name=conv.$k.$m
        {
            echo "!to \"$name.prg\", cbm"
            cat out/conv_syms.asm
            section src/tools/conv/$m.asm common
            section src/tools/conv/$m.asm $kind
            [ -f src/tools/conv/${m}_tables.asm ] && section src/tools/conv/${m}_tables.asm $kind
            echo "module_code_end"
        } > out/$name.asm
        python3 tools/acmelite.py out/$name.asm out/$name.prg out/$name.sym > out/$name.log || { cat out/$name.log; exit 1; }
    done
done
python3 - $CONV_MODULES <<'PY'
import sys
def syms(n):
    return {k: int(v[1:], 16) for k, v in (l.strip().split(' = ') for l in open('out/%s.sym' % n))}
core = syms('conv')
assert core['program_vars_end'] <= core['READER_AREA'], "conv: variables run into the reader's area"
print("conv: code $0801-$%04x, variables end $%04x; modules from $%04x, buffers $%04x-$%04x"
      % (core['common_end'] - 1, core['program_vars_end'] - 1, core['READER_AREA'],
         core['BUFFERS_START'], core['OUT_BUF_END'] - 1))
for m in sys.argv[1:]:
    for k, start, end in (('r', 'READER_AREA', 'WRITER_AREA'), ('w', 'WRITER_AREA', 'BUFFERS_START')):
        s = syms('conv.%s.%s' % (k, m))
        size = s['module_end'] - core[start]
        assert s['module_end'] <= core[end], "conv.%s.%s is too big: %d bytes" % (k, m, size)
        print("  conv.%s.%-9s %5d bytes (of %d)" % (k, m, size, core[end] - core[start]))
PY
[ $? -eq 0 ] || exit 1
# test build: SPELL with a word table of 768 bytes (exercises the rounds of letters)
if [ -f out/spell.asm ]; then
  sed 's/^HEAP_END     = HASH_LOW /HEAP_END     = heap_start+768 /' out/spell.asm | sed 's/^!to "spell.prg"/!to "spell_small.prg"/' > out/spell_small.asm
  grep -q '^HEAP_END     = heap_start+768' out/spell_small.asm || { echo "spell_small: HEAP_END not found"; exit 1; }
  python3 tools/acmelite.py out/spell_small.asm out/spell_small.prg out/spell_small.sym > /dev/null || exit 1
fi
extra=""
for t in spell dict conv; do [ -f out/$t.prg ] && extra="$extra out/$t.prg:$t:prg"; done
# the splash screen the tools show as they start: PRD Labs' logo, which is
# not under the GPL (see TRADEMARKS.md). Without brand/splash.png the disk
# has no SPLASH file, and the tools start without a splash screen.
rm -f out/splash.prg
if [ -f brand/splash.png ]; then
  python3 tools/mksplash.py brand/splash.png out/splash.prg > /dev/null || exit 1
  extra="$extra out/splash.prg:splash:prg"
fi
for m in $CONV_MODULES; do for k in r w; do extra="$extra out/conv.$k.$m.prg:conv.$k.$m:prg"; done; done
python3 tools/mkd64.py out/vi64.d64 "vi64 v1" "64" out/vi64.prg:vi64:prg out/vi64help.seq:vi64help:seq out/slice.prg:slice:prg out/splice.prg:splice:prg $extra
