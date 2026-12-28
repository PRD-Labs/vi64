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

"""CONV, the format converter: run in the simulator and compared with
tools/convref.py, the same conversions in Python. The CVT files it makes
are also taken apart here without convref, and real geoWrite documents
are laid out on the simulated disk's sectors for its block reads."""
import sys, os, random, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tools'))
sys.path.insert(0, os.path.dirname(__file__))
from test_vi64 import P, check, eq, FAILS
from test_spell import Machine, doc
from harness import Ed
from c64sim import Drive as SimDrive, DFile
import convref

OUT = os.path.join(os.path.dirname(__file__), '..', 'out')
MODULES = ('ascii', 'baudot', 'ebcdic', 'speedscr', 'geowrite', 'cpm', 'atascii', 'apple',
           'screen', 'zx81', 'spectrum', 'iff')


def module_files():
    """CONV's modules, as files on a disk"""
    return {P('conv.%s.%s' % (k, m)): DFile('PRG', open(os.path.join(OUT, 'conv.%s.%s.prg' % (k, m)), 'rb').read())
            for m in MODULES for k in 'rw'}


def Drive(dev=8, modules=True):
    """a simulated drive; drive 8 has CONV's modules, as CONV's own disk would"""
    d = SimDrive(dev)
    if dev == 8 and modules:
        d.files.update(module_files())
    return d


def loads(d):
    """the modules loaded (each start also looks for SPLASH: see test_splash.py)"""
    return [l[1] for l in d.log if l[0] == 'load' and l[1] != P('splash')]

# The tests name formats by convref's letters (FORMATS) and a format's
# option by its answer ("1" for the first); CONV asks for them by system
# (KEYS). ASCII's options are the systems that write it differently.
OPTION_NAMES = {'a': {'1': {'eol': 'crlf'}, '2': {'eol': 'lf'}, '3': {'eol': 'cr'},
                      '4': {'eol': 'cr', 'charset': 'bbc'}, '5': {'eol': 'lf', 'charset': 'latin1'}},
                'b': {'1': 'ita2', '2': 'ustty'},
                'e': {'1': 'lines', '2': 'records'},
                'i': {'1': 'dos', '2': 'prodos'},
                'd': {'1': 'c64', '2': 'vic20', '3': '80'},
                'z': {'1': 'zx81', '2': 'zx80', '3': 'spectrum', '4': 'tasword'}}
OPTION_KEY = {'b': 'baudot', 'e': 'ebcdic', 'i': 'apple', 'd': 'screen', 'z': 'zx'}
FORMATS = 'pabesgctidzf'
# where each is in CONV's menu: the line in each list opened on the way
# (the systems' first: 0 is PETSCII; ASCII: IBM PC, Unix, Mac, BBC Micro,
# RISC OS)
SYSTEMS = ['petscii', 'acorn', 'apple', 'atari', 'commodore', 'cp/m', 'dec', 'ibm', 'sinclair',
           'teletype', 'unix']
MENU = {'p': (0,), 's': (4, 0), 'g': (4, 1), 'c': (5,), 't': (3,), 'f': (4, 5, 1),
        'a': {'1': (7, 0), '2': (10,), '3': (2, 2), '4': (1, 0), '5': (1, 1)},
        'b': {'1': (9, 0), '2': (9, 1)}, 'e': {'1': (7, 1), '2': (7, 2)},
        'i': {'1': (2, 0), '2': (2, 1)}, 'd': {'1': (4, 2), '2': (4, 3), '3': (4, 4)},
        'z': {'1': (8, 0), '2': (8, 1), '3': (8, 2), '4': (8, 3)}}
AMIGA_TEXT = (4, 5, 0)                  # ASCII again: LF, Latin-1 (as RISC OS)


def menu_keys(*path):
    """the cursor keys and RETURNs that choose a line in each list"""
    return ''.join('{down}' * line + '{ret}' for line in path)


DEFAULT_ANSWERS = {'a': '1', 'b': '1', 'e': '1', 'i': '1', 'd': '1y', 'z': '1'}
# a screen dump's answers: the screen, then (when written) colours or not
TARGET_OPTIONS = {'a': ['1', '2', '3', '4', '5'], 'b': ['1', '2'], 'e': ['1', '2'], 'i': ['1', '2'],
                  'd': ['1y', '1n', '2y', '2n', '3y', '3n'], 'z': ['1', '2', '3', '4']}
SOURCE_OPTIONS = {'a': ['1', '4', '5'], 'b': ['1', '2'], 'e': ['1', '2'], 'd': ['1y', '2n', '3y', '3n'],
                  'z': ['1', '2', '3', '4']}
TYPES = {'s': 'PRG', 'd': 'PRG'}


def opts(fmt, answer, target, name=b''):
    o = {}
    answer = answer or DEFAULT_ANSWERS.get(fmt, '')
    if fmt == 'a':
        o.update(OPTION_NAMES['a'][answer])
    elif fmt in OPTION_KEY:
        o[OPTION_KEY[fmt]] = OPTION_NAMES[fmt][answer[0]]
    if fmt == 'd' and target:
        o['colours'] = answer[1:] == 'y'
    if fmt == 'g' and target:
        o['name'] = name
    return o


def answers(fmt, answer='', target=False):
    """the keys for a format and its option"""
    answer = answer or DEFAULT_ANSWERS.get(fmt, '')
    place = MENU[fmt]
    if isinstance(place, dict):
        place = place[answer[0]]
    keys = menu_keys(*place)
    if fmt == 'd' and target:
        keys += answer[1:]                      # colour memory too?
    return keys


def plain_screen(mc):
    """the screen, the bar's line as plain text"""
    return '\n'.join(mc.m.screen_plain(r).rstrip() for r in range(25))


def bar_line(mc):
    """the menu's line with the bar on it (reversed)"""
    rows = [r for r in range(25) if all(mc.m.mem[0x400 + 40 * r + c] & 0x80 for c in range(36, 40))]
    return mc.m.screen_plain(rows[0]).rstrip() if len(rows) == 1 else rows


def conv(mc, src, sfmt, dst, dfmt, sopt='', dopt='', more='', quit=True):
    keys = (src + '{ret}' + answers(sfmt, sopt, False) + dst + '{ret}'
            + answers(dfmt, dopt, True) + more)
    mc.run('conv', keys)
    if quit and not mc.done:
        mc.keys('{ret}')
    return mc


def expect(data, sfmt, dfmt, sopt='', dopt='', name=b'', sectors=None):
    oi = opts(sfmt, sopt, False)
    if sectors is not None:
        oi['sectors'] = sectors
    pet = convref.READERS[sfmt](data, oi)
    return convref.WRITERS[dfmt](pet, opts(dfmt, dopt, True, name)), convref.lines_of(pet)


def screen_has(mc, text):
    return text in mc.screen()


def sample_text():
    """PETSCII with every kind of character"""
    t = bytearray(P('The Quick Brown Fox jumps over the lazy dog. 0123456789\n'))
    t += P('Punctuation: !"#$%&\'()*+,-./:;<=>?@[]\n')
    t += bytes([0x5c, 0x5e, 0x5f, 0xa4, 0xc0, 0xdb, 0xdc, 0xdd, 0xde, 0x60, 0x7b, 0xff, 0x0d])
    t += bytes(range(0x20, 0x100)) + b'\r'
    t += bytes([0x12]) + P('lm5') + bytes([0x92]) + P(' format, ') + bytes([0x05, 0x1c, 0xa0]) + b'\r\r'
    t += P('last line without return')
    return bytes(t)


# ---------------------------------------------------------------- every pair
def t_every_pair():
    """each format to each, with each answer to the format's question"""
    base = sample_text()
    started = time.time()
    for sfmt in FORMATS:
        for sopt in SOURCE_OPTIONS.get(sfmt, ['']):
            # the source: the sample written in that format
            src = convref.WRITERS[sfmt](base, opts(sfmt, sopt, True, P('src')))
            for dfmt in FORMATS:
                for dopt in TARGET_OPTIONS.get(dfmt, ['']):
                    d = Drive()
                    d.files[P('src')] = convref_file(src, sfmt)
                    mc = Machine(d)
                    conv(mc, 'src', sfmt, 'dst', dfmt, sopt, dopt)
                    want, lines = expect(src, sfmt, dfmt, sopt, dopt, P('dst'))
                    tag = '%s%s -> %s%s' % (sfmt, sopt, dfmt, dopt)
                    eq(d.get(P('dst')), want, tag)
                    check(d.files[P('dst')].type == TYPES.get(dfmt, 'SEQ'), tag + ': file type')
                    check(mc.done, tag + ': quit')
                    check(P('conv.tmp') not in d.files, tag + ': conv.tmp gone')
                    check('%d lines, %d bytes' % (lines, len(want)) in mc.screen(),
                          tag + ': totals ' + mc.screen())
                    check(not d.ch, tag + ': files closed')
    print('  (every pair: %.0f s)' % (time.time() - started))
    check(len(FORMATS) == 12, 'twelve formats')


def convref_file(data, fmt):
    from c64sim import DFile
    return DFile(TYPES.get(fmt, 'SEQ'), data)


# ---------------------------------------------------------------- readers
def t_ascii_line_ends_and_bytes():
    """CR, LF, CR LF, LF CR; TAB to multiples of 8; UTF-8; controls"""
    src = (b'one\r\ntwo\nthree\rfour\n\rfive\r\r\nsix\tx\t\ty\n'
           b'12345678\tz\n' + 'caf\u00e9 \u20ac1 na\u00efve\n'.encode('utf-8')
           + b'latin \xe9\xa3 \x01\x07\x1b[0m\x7f end')
    d = Drive()
    d.put_seq(P('a.txt'), src)
    mc = Machine(d)
    conv(mc, 'a.txt', 'a', 'out', 'p')
    want, _ = expect(src, 'a', 'p')
    eq(d.get(P('out')), want, 'ascii read')
    t = want.split(b'\r')
    # LF CR is one line end (the BBC Micro's); CR CR LF is two
    eq(t[:6], [P('one'), P('two'), P('three'), P('four'), P('five'), b''], 'line ends')
    eq(t[6], P('six') + b' ' * 5 + P('x') + b' ' * 15 + P('y'), 'tabs')
    eq(t[7], P('12345678') + b' ' * 8 + P('z'), 'a tab at a tab stop')
    eq(t[8], P('caf? ?1 na?ve'), 'utf-8')


def t_baudot_shifts_and_variants():
    """LTRS/FIGS, NUL, CR CR LF, the two variants' differences"""
    # "RY 123" then figures D, J, S, Z
    src = bytes([31, 10, 21, 4, 27, 23, 19, 1, 0, 8, 8, 2, 9, 11, 5, 17, 2, 31, 30, 2])
    for opt, want_figs in (('1', P("'+")), ('2', b'$\'"')):
        d = Drive()
        d.put_seq(P('tty'), src)
        mc = Machine(d)
        conv(mc, 'tty', 'b', 'out', 'p', sopt=opt)
        want, _ = expect(src, 'b', 'p', sopt=opt)
        eq(d.get(P('out')), want, 'baudot read ' + opt)
        eq(want.split(b'\r')[0], bytes([0xd2, 0xd9]) + P(' 123'), 'letters and figures')
        eq(want.split(b'\r')[1], want_figs, 'variant ' + opt)
    # writing: shifts only when needed, unknown characters as "?"
    d = Drive()
    d.put_seq(P('t'), P('Ab 12 a.b\nx[y]\n'))
    mc = Machine(d)
    conv(mc, 't', 'p', 'out', 'b', dopt='2')
    want, _ = expect(P('Ab 12 a.b\nx[y]\n'), 'p', 'b', dopt='2')
    eq(d.get(P('out')), want, 'baudot written')
    eq(want[:6], bytes([31, 3, 25, 4, 27, 23]), 'LTRS A B space FIGS 1')


def t_ebcdic_lines_and_cards():
    text = P('Hello, World! 1+1=2\n\n') + P('x' * 85) + b'\r' + P('{tail} |~|')
    for opt in '12':
        d = Drive()
        d.put_seq(P('t'), text)
        mc = Machine(d)
        conv(mc, 't', 'p', 'ebc', 'e', dopt=opt)
        want, _ = expect(text, 'p', 'e', dopt=opt)
        eq(d.get(P('ebc')), want, 'ebcdic written ' + opt)
        if opt == '2':
            eq(len(want) % 80, 0, 'whole cards')
            eq(want[:5], bytes([0xc8, 0x85, 0x93, 0x93, 0x96]), 'Hello')
        # and back
        mc = Machine(d)
        conv(mc, 'ebc', 'e', 'back', 'p', sopt=opt)
        want2, _ = expect(want, 'e', 'p', sopt=opt)
        eq(d.get(P('back')), want2, 'ebcdic read ' + opt)
    # EBCDIC from elsewhere: CR LF, LF, NL; controls and non-ASCII characters
    src = bytes([0xc1, 0x0d, 0x25, 0xc2, 0x25, 0xc3, 0x15, 0x4a, 0x5f, 0x05, 0xc4, 0x00, 0xff, 0x15])
    d = Drive()
    d.put_seq(P('mf'), src)
    mc = Machine(d)
    conv(mc, 'mf', 'e', 'out', 'a', sopt='1', dopt='2')
    want, _ = expect(src, 'e', 'a', sopt='1', dopt='2')
    eq(d.get(P('out')), want, 'ebcdic to ascii')
    eq(want, b'A\nB\nC\n??      D\n', 'what that is')


def t_speedscript_format_commands():
    """screen codes, RETCHAR, format commands (bit 7) as reversed text"""
    body = bytes([0x8c, 0xb1, 0xb0, 0x92, 0xb7, 0xb5, 31, 0x14, 0x08, 0x05, 32, 0x41,
                  0x60, 0x1c, 0x5e, 31, 31, 0x81]) + bytes(range(0, 31)) + bytes(range(32, 128))
    src = bytes([0x00, 0x21]) + body
    d = Drive()
    d.files[P('ss')] = convref_file(src, 's')
    mc = Machine(d)
    conv(mc, 'ss', 's', 'out', 'p')
    want, _ = expect(src, 's', 'p')
    eq(d.get(P('out')), want, 'speedscript read')
    eq(want[:9], bytes([0x12, 0x4c, 0x31, 0x30, 0x52, 0x37, 0x35, 0x92, 0x0d]),
       'format commands reversed: l10r75')
    eq(want[9:15], P('the A') + bytes([0xa0]), 'text and a shifted space')
    # and back: the same bytes, but screen code $60 (a shifted blank) is
    # written as a blank, as SpeedScript itself stores one
    mc = Machine(d)
    conv(mc, 'out', 'p', 'again', 's')
    eq(d.get(P('again')), src[:2] + bytes(0x20 if b == 0x60 else b for b in src[2:]),
       'speedscript written back')


def t_speedscript_too_big():
    """more than 44,543 characters: refused, nothing left behind"""
    text = P(('%-39s\n' % 'x') * 1114)              # 44,560 characters
    d = Drive()
    d.put_seq(P('big'), text)
    d.put_seq(P('ss'), b'old')
    mc = Machine(d)
    conv(mc, 'big', 'p', 'ss', 's', more='y', quit=False)
    check('too big for speedscript' in mc.text(), mc.text())
    check(mc.done, 'leaves')
    eq(d.get(P('ss')), b'old', 'the old file kept')
    check(P('conv.tmp') not in d.files, 'conv.tmp gone')
    check('ss is unchanged.' in mc.text(), mc.text())
    check(not d.ch, 'files closed')
    # just fits
    text = P('a' * convref.SS_MAX)
    d = Drive()
    d.put_seq(P('big'), text)
    mc = Machine(d)
    conv(mc, 'big', 'p', 'ss', 's')
    eq(len(d.get(P('ss'))), convref.SS_MAX + 2, '44,543 characters fit')


# ---------------------------------------------------------------- geoWrite
def parse_cvt(data):
    """a CVT file taken apart (without convref)"""
    blocks = [data[i:i + 254] for i in range(0, len(data), 254)]
    assert all(len(b) == 254 for b in blocks), 'whole blocks'
    entry, info, table = blocks[0], blocks[1], blocks[2]
    assert entry[30:58] == b'PRG formatted GEOS file V1.0'
    assert entry[58:] == bytes(196)
    records, pos = [], 3
    for i in range(127):
        a, b = table[2 * i], table[2 * i + 1]
        if (a, b) == (0, 0xff):
            records.append(None)
            continue
        assert a, 'no end marker in a geoWrite table'
        rec = b''.join(blocks[pos:pos + a])
        records.append(rec[:(a - 1) * 254 + b - 1])
        assert rec[(a - 1) * 254 + b - 1:] == bytes(len(rec) - ((a - 1) * 254 + b - 1)), 'padded with zeros'
        pos += a
    assert pos == len(blocks), 'no blocks left over'
    return entry, info, records


def geo_text(records):
    """the ASCII text of the pages (headers taken off)"""
    out = []
    for r in records:
        if r is None:
            break
        assert r[:31] == convref.PAGE_HEADER
        out.append(r[31:])
    return out


def t_geowrite_cvt_written():
    text = P('Dear Reader,\n\n') + P('This is a long paragraph of words. ' * 40) + b'\r'
    text += b''.join(P('line %d of a list\n' % i) for i in range(120))
    d = Drive()
    d.put_seq(P('letter'), text)
    mc = Machine(d)
    conv(mc, 'letter', 'p', 'letter.cvt', 'g')
    got = d.get(P('letter.cvt'))
    want, _ = expect(text, 'p', 'g', name=P('letter.cvt'))
    eq(got, want, 'the CVT file')
    entry, info, records = parse_cvt(got)
    eq(entry[:3], bytes([0x83, 0, 0]), 'a USR file')
    eq(entry[3:19], b'letter' + b'\xa0' * 10, 'named without .cvt, in ASCII')
    eq(entry[21:23], bytes([1, 7]), 'VLIR, application data')
    eq(info[0x4d - 2:0x4d - 2 + 17], b'Write Image V2.0\0', 'class')
    eq(info[0x75 - 2:0x75 - 2 + 17], b'geoWrite    V2.1\0', 'parent application')
    pages = geo_text(records)
    check(len(pages) >= 3, 'several pages: %d' % len(pages))
    check(all(len(p) <= convref.GEO_TEXT_MAX + 1 for p in pages), 'pages fit geoWrite')
    eq(b''.join(pages), b'Dear Reader,\r\r' + b'This is a long paragraph of words. ' * 40 + b'\r'
       + b''.join(b'line %d of a list\r' % i for i in range(120)), 'the text, in order')
    eq(records[len(pages):], [None] * (127 - len(pages)), 'the other records: in use, empty')
    blocks = sum((len(r) + 253) // 254 for r in records if r is not None) + 2
    eq(entry[28] | entry[29] << 8, blocks, 'size in blocks')
    # an empty document still has a page
    d.put_seq(P('empty'), b'\r')
    mc = Machine(d)
    conv(mc, 'empty', 'p', 'e.cvt', 'g')
    entry, info, records = parse_cvt(d.get(P('e.cvt')))
    eq(geo_text(records), [b'\r'], 'one page')
    d.put_seq(P('nothing'), bytes([0x12, 0x92]))
    mc = Machine(d)
    conv(mc, 'nothing', 'p', 'n.cvt', 'g')
    entry, info, records = parse_cvt(d.get(P('n.cvt')))
    eq(geo_text(records), [b''], 'an empty page')


def t_geowrite_too_long():
    text = b''.join(P('%d\n' % i) for i in range(61 * convref.GEO_LINES + 1))
    d = Drive()
    d.put_seq(P('long'), text)
    mc = Machine(d)
    conv(mc, 'long', 'p', 'long.cvt', 'g', quit=False)
    check('too long for geowrite' in mc.text(), mc.text())
    check(mc.done, 'leaves')
    check(P('long.cvt') not in d.files and P('conv.tmp') not in d.files, 'nothing left')
    # 61 pages exactly
    text = b''.join(P('%d\n' % i) for i in range(61 * convref.GEO_LINES))
    d.put_seq(P('long'), text)
    mc = Machine(d)
    conv(mc, 'long', 'p', 'long.cvt', 'g')
    entry, info, records = parse_cvt(d.get(P('long.cvt')))
    eq(len(geo_text(records)), 61, '61 pages')


def page(text, ruler=convref.RULER, card=convref.CARDSET):
    return ruler + card + text


def t_geowrite_cvt_read():
    """CVT files: escapes, page breaks, tabs, pages that split a line"""
    p1 = page(b'Title\r\x17\x0d\x00\x40Bold\x17\x09\x00\x00 text\x0c\rmore\tx')
    p2 = page(b' joined\rpic \x10\x05\x10\x00\x40here\r\x11' + bytes(26) + b'after ruler\x7f\xa9\r')
    p3 = bytes([0]) + bytes(19) + b'geoWrite 1 page\x08' + bytes(19) + b'x\xf5' + bytes(10) + b'y\r'
    cvt = bytearray(convref.write_geowrite(b'', {'name': P('doc')}))
    # put our pages in place of the empty one
    entry, info = cvt[:254], cvt[254:508]
    table = bytearray()
    body = bytearray()
    for r in (p1, p2, p3):
        n = len(r)
        table += bytes([(n - 1) // 254 + 1, (n - 1) % 254 + 2])
        body += r + bytes(-n % 254)
    table += bytes([0, 0xff]) * 2 + bytes([1, 255])   # after an empty record: ignored
    table += bytes(254 - len(table))
    body += b'X' * 254
    data = bytes(entry + info + table + body)
    d = Drive()
    d.put_seq(P('doc.cvt'), data)
    mc = Machine(d)
    conv(mc, 'doc.cvt', 'g', 'out', 'a', dopt='2')
    want, _ = expect(data, 'g', 'a', dopt='2')
    eq(d.get(P('out')), want, 'cvt read')
    eq(want, b'Title\nBold text\n\nmore    x joined\npic here\nafter ruler\ngeoWrite 1 pagexy\n',
       'what it says')
    # not a document: refused
    for bad in (data[:30] + b'SEQ' + data[33:], data[:21] + b'\0' + data[22:],
                data[:254 + 75] + b'Paint' + data[254 + 80:], b'hello\r', bytes(254) + b'x'):
        d = Drive()
        d.put_seq(P('doc.cvt'), bad)
        mc = Machine(d)
        conv(mc, 'doc.cvt', 'g', 'out', 'p', quit=False)
        check('not a geowrite document' in mc.text(), 'refused: ' + mc.text()[-80:])
        check(mc.done and P('out') not in d.files and P('conv.tmp') not in d.files, 'nothing made')
        check(not d.ch, 'files closed')


def t_geowrite_round_trip():
    """PETSCII -> CVT -> PETSCII gives the text back (as geoWrite has it)"""
    text = sample_text()
    d = Drive()
    d.put_seq(P('t'), text)
    mc = Machine(d)
    conv(mc, 't', 'p', 't.cvt', 'g')
    mc = Machine(d)
    conv(mc, 't.cvt', 'g', 'back', 'p')
    via_ascii = convref.read_ascii(convref.write_ascii(text, {'eol': 'cr'}), {})
    eq(d.get(P('back')), via_ascii, 'as through ASCII')


def real_doc(d, name, pages, path=None, end=None, track=3):
    idx = d.put_vlir(P(name), pages, path=path, end=end, track=track)
    return idx


def t_geowrite_real_document():
    """a document on the disk: its blocks read with U1"""
    long = b'A long page. ' * 60 + b'\r'           # several blocks
    p1 = page(b'First page\r' + long)
    p2 = page(b'Second\r\x11' + bytes(26)[:10])      # an escape split by the end of
    p2 = p2 + bytes(16) + b'page\r'                 # a block, perhaps
    pages = [p1, p2, page(b'third\r')]
    for track, partition_answer, pnum in ((3, 'doc', 0), (40, '3:doc', 3), (5, '//docs/:doc', 0),
                                          (7, '12//docs/:doc', 12)):
        d = Drive()
        path = P('docs') if 'docs' in partition_answer else None
        if path:
            d.mkdir(path)
        idx = real_doc(d, 'doc', pages + [None, page(b'not a page\r')], path=path, track=track)
        mc = Machine(d)
        conv(mc, partition_answer, 'g', 'out', 'p')
        want, lines = expect(idx, 'g', 'p', sectors=d.sectors)
        eq(d.get(P('out'), path=path), want, 'real document from ' + partition_answer)
        check(want.startswith(P('First page\r')) and want.endswith(P('third\r')), 'its text')
        u1 = [l for l in d.log if l[0] == 'u1']
        check(u1 and all(l[1] == 6 and l[2] == pnum for l in u1),
              partition_answer + ': U1 on channel 6, partition %d: %r' % (pnum, u1[:2]))
        eq(len(u1), sum((len(p) + 253) // 254 for p in pages), 'each block read once')
        check(mc.done and not d.ch, 'closed')
    # on drive 9, the target on drive 8: the blocks come from drive 9
    d, d9 = Drive(8), Drive(9)
    idx = real_doc(d9, 'doc', pages)
    mc = Machine(d, more=(d9,))
    conv(mc, '#9 doc', 'g', '#8 out', 'p')
    want, _ = expect(idx, 'g', 'p', sectors=d9.sectors)
    eq(d.get(P('out')), want, 'from drive 9')
    check([l for l in d9.log if l[0] == 'u1'] and not [l for l in d.log if l[0] == 'u1'],
          'block reads sent to drive 9')
    check(mc.done and not d.ch and not d9.ch, 'closed')
    # a document of geoWrite 1 (its pages start with 0)
    d = Drive()
    real_doc(d, 'old', [bytes(20) + b'old text\r'])
    mc = Machine(d)
    conv(mc, 'old', 'g', 'out', 'p')
    eq(d.get(P('out')), P('old text\r'), 'geoWrite 1')


def t_geowrite_real_errors():
    # the first page does not start like one
    d = Drive()
    real_doc(d, 'doc', [b'just text\r'])
    mc = Machine(d)
    conv(mc, 'doc', 'g', 'out', 'p', quit=False)
    check('not a geowrite document' in mc.text(), mc.text()[-80:])
    check(mc.done and not d.ch and P('conv.tmp') not in d.files, 'left cleanly')
    # a chain that loops
    d = Drive()
    real_doc(d, 'doc', [page(b'x' * 300)])
    t, s = d.get(P('doc'))[0], d.get(P('doc'))[1]
    first = d.sectors[(t, s)]
    nxt = (first[0], first[1])
    d.sectors[nxt][0:2] = bytes([t, s])             # the second block leads back
    mc = Machine(d)
    conv(mc, 'doc', 'g', 'out', 'p', quit=False)
    check('damaged' in mc.text(), mc.text()[-80:])
    check(mc.done and not d.ch and P('out') not in d.files, 'left cleanly')
    # a block the drive cannot read
    d = Drive()
    real_doc(d, 'doc', [page(b'x' * 300)])
    first = d.sectors[(d.get(P('doc'))[0], d.get(P('doc'))[1])]
    first[0:2] = bytes([99, 99])
    mc = Machine(d)
    conv(mc, 'doc', 'g', 'out', 'p', quit=False)
    check('66,illegal track or sector,99,99' in mc.screen().lower(), mc.screen())
    check(mc.done and not d.ch and P('out') not in d.files, 'left cleanly')


# ---------------------------------------------------------------- CP/M, ATASCII, Apple II
def t_cpm():
    """^Z ends the text and pads whole 128-byte records; bit 7 is cleared"""
    src = b'Line one\r\nline two\x8d\nWordSta\xf2 text\r\n\x1aafter the end\x1a\x1a'
    d = Drive()
    d.put_seq(P('cpm'), src)
    mc = Machine(d)
    conv(mc, 'cpm', 'c', 'out', 'a', dopt='2')
    want, _ = expect(src, 'c', 'a', dopt='2')
    eq(d.get(P('out')), want, 'cp/m read')
    eq(want, b'Line one\nline two\nWordStar text\n', 'up to the ^Z, bit 7 cleared')
    for n in (0, 1, 124, 125, 126, 127, 128, 300):
        text = P('x' * n + '\n') if n else b'\r'
        d = Drive()
        d.put_seq(P('t'), text)
        mc = Machine(d)
        conv(mc, 't', 'p', 'cpm', 'c')
        want, _ = expect(text, 'p', 'c')
        got = d.get(P('cpm'))
        eq(got, want, 'cp/m written, %d characters' % n)
        check(len(got) % 128 == 0 and got.rstrip(b'\x1a').endswith(b'\r\n')
              and got[len(got.rstrip(b'\x1a'))] == 0x1a, 'whole records ending in ^Z: %d' % n)


def t_atascii():
    """EOL, TAB, inverse video both ways, graphics, controls"""
    src = bytes([0x48, 0x69, 0x20, 0x7c, 0x9b])                      # Hi |
    src += bytes([0xc9, 0xee, 0xf6, 0x20, 0x41, 0xa0, 0xc2, 0x9b])  # Inv A [inverse blank] B
    src += bytes([0x00, 0x14, 0x60, 0x7b, 0x7d, 0x7e, 0x1c, 0x9c, 0xfd, 0x58, 0x9b])
    src += bytes([0x41, 0x7f, 0x42, 0x9b, 0xc1])                     # A tab B, then inverse at the end
    d = Drive()
    d.put_seq(P('atari'), src)
    mc = Machine(d)
    conv(mc, 'atari', 't', 'out', 'p')
    want, lines = expect(src, 't', 'p')
    eq(d.get(P('out')), want, 'atascii read')
    t = want.split(b'\r')
    eq(t[0], bytes([0xc8, 0x49, 0x20, 0xdd]), 'Hi |')
    eq(t[1], bytes([0x12, 0xc9, 0x4e, 0x56, 0x92, 0x20, 0xc1, 0x12, 0x20, 0xc2, 0x92]), 'inverse')
    eq(t[2], P('????') + bytes([0xd8]), 'graphics and controls')
    eq(t[3], bytes([0xc1]) + b' ' * 7 + bytes([0xc2]), 'tab')
    eq(t[4], bytes([0x12, 0xc1, 0x92]), 'inverse at the end')
    # and back: the same bytes, but the graphics are "?" now and the controls gone
    mc = Machine(d)
    conv(mc, 'out', 'p', 'again', 't')
    want2, _ = expect(want, 'p', 't')
    eq(d.get(P('again')), want2, 'atascii written')
    eq(want2[:13], src[:13], 'text and inverse video kept')
    # what ATASCII lacks
    text = P('a`b') + bytes([0x7b]) + P('c~d_e')
    d.put_seq(P('t'), text)
    mc = Machine(d)
    conv(mc, 't', 'p', 'at', 't')
    eq(d.get(P('at')), b'a?b?c?d_e', '` { ~ are "?" (_ is there)')


def t_apple():
    """bit 7 cleared when read; set by DOS 3.3 and clear for ProDOS when written"""
    src = bytes(c | 0x80 for c in b'HELLO, Apple\r') + b'prodos line\r'
    d = Drive()
    d.put_seq(P('apple'), src)
    mc = Machine(d)
    conv(mc, 'apple', 'i', 'out', 'a', dopt='2')
    eq(d.get(P('out')), b'HELLO, Apple\nprodos line\n', 'apple ii read')
    for opt, hi in (('1', 0x80), ('2', 0)):
        mc = Machine(d)
        conv(mc, 'out', 'a', 'a' + opt, 'i', dopt=opt)
        eq(d.get(P('a' + opt)), bytes(c | hi for c in b'HELLO, Apple\rprodos line\r'),
           'apple ii written ' + opt)
        check(mc.done, 'done ' + opt)
    check('! Apple\n## apple ii prodos (prodos 8)' in mc.text(), 'chosen: ' + mc.text())


# ---------------------------------------------------------------- screen dumps
def c64_screen(rows):
    """screen codes from rows of (text, reversed) in PETSCII, blanks after"""
    cells = bytearray([0x20]) * 1000
    for r, (text, rvs) in enumerate(rows):
        for i, p in enumerate(text):
            cells[r * 40 + i] = convref.pet_to_screen(convref.norm_pet(p)) | (0x80 if rvs else 0)
    return cells


def t_screen_dump_read():
    """sizes, load addresses, colour memory, blanks, reverse"""
    cells = c64_screen([(P('Hello  '), False), (b'', False), (P('inverse'), True),
                        (P('x' * 40), False)])
    colours = bytearray([14]) * 1000
    colours[0:5] = bytes([1, 1, 2, 2, 2])        # white He, red llo
    colours[5:40] = bytes([7]) * 35              # yellow blanks: not seen
    colours[80:87] = bytes([0xf7]) * 7           # yellow (the high bits are not the colour's)
    colours[120:160] = bytes([14]) * 40
    first = (bytes([0x05, 0xc8, 0x45, 0x1c, 0x4c, 0x4c, 0x4f, 0x0d, 0x0d, 0x9e, 0x12])
             + P('inverse') + bytes([0x92, 0x0d, 0x9a]) + P('x' * 40) + b'\r')
    for name, data, want in (
            ('screen only', cells, P('Hello\n\n') + bytes([0x12]) + P('inverse') + bytes([0x92, 0x0d])
             + P('x' * 40 + '\n')),
            ('with an address', bytes([0, 4]) + cells, None),
            ('its whole 1K', cells + bytes(24), None),
            ('with colours', cells + colours, first),
            ('1K with colours', cells + bytes(24) + colours, first),
            ('two 1Ks', cells + bytes(24) + colours + bytes(24), first),
            ('address, two 1Ks', bytes([0, 4]) + cells + bytes(24) + colours + bytes(24), first),
            ('short', cells[:85], P('Hello\n\n') + bytes([0x12]) + P('inver') + bytes([0x92, 0x0d]))):
        d = Drive()
        d.files[P('dump')] = DFile('PRG', bytes(data))
        mc = Machine(d)
        conv(mc, 'dump', 'd', 'out', 'p', sopt='1')
        exp, _ = expect(bytes(data), 'd', 'p', sopt='1')
        eq(d.get(P('out')), exp, name)
        if want is not None:
            eq(exp, want, name + ': what it is')
    # an empty screen
    d = Drive()
    d.files[P('dump')] = DFile('PRG', bytes([0x20]) * 1000)
    mc = Machine(d)
    conv(mc, 'dump', 'd', 'out', 'p', sopt='1')
    check('0 lines, 0 bytes' in mc.text(), 'no text: ' + mc.text())
    # the VIC-20: 22 x 23, colours 0-7 (bit 3 is multicolour)
    cells = bytearray([0x20]) * 506
    cells[22:25] = bytes([1, 2, 3])
    colours = bytearray([6]) * 506
    colours[22:25] = bytes([6, 0x0a, 0x0a])      # blue, then red (multicolour)
    d = Drive()
    d.files[P('vic')] = DFile('PRG', bytes([0, 0x1e]) + cells + colours)
    mc = Machine(d)
    conv(mc, 'vic', 'd', 'out', 'p', sopt='2')
    eq(d.get(P('out')), b'\r' + P('a') + bytes([0x1c]) + P('bc') + b'\r', 'vic-20')
    # the VDC: attributes reverse (bit 6), RGBI colours, bit 7 the character set
    cells = bytearray([0x20]) * 2000
    cells[0:4] = bytes([1, 2, 0x83, 4])
    attrs = bytearray([0x8f]) * 2000              # white (the usual), lower case set
    attrs[1] = 0x48                               # reversed by its attribute, dark red
    attrs[2] = 0x4f                               # reversed twice: not reversed
    attrs[3] = 0x07                               # light cyan
    for data in (cells + attrs, bytes([0, 0x80]) + cells + bytes(48) + attrs + bytes(48)):
        d = Drive()
        d.files[P('vdc')] = DFile('PRG', bytes(data))
        mc = Machine(d)
        conv(mc, 'vdc', 'd', 'out', 'p', sopt='3')
        eq(d.get(P('out')), P('a') + bytes([0x1c, 0x12]) + P('b') + bytes([0x05, 0x92]) + P('c')
           + bytes([0x9f]) + P('d') + b'\r', 'vdc %d bytes' % len(data))


def t_screen_dump_written():
    """printed as the C64 prints: wraps, RETURN, cursor keys, HOME, CLR"""
    text = (P('Top') + b'\r' + P('x' * 40) + b'\r' + P('after the full row') + b'\r'
            + bytes([0x11, 0x1d, 0x1d]) + P('down') + bytes([0x91, 0x9d]) + P('U')
            + bytes([0x13]) + P('H') + bytes([0x12]) + P('rv') + b'\r' + P('n')
            + bytes([0x1c]) + P('red') + bytes([0x9a, 0x9d, 0x9d, 0x9d, 0x9d, 0x9d]) + P('lb'))
    for opt, name in (('1y', 'c64'), ('2y', 'vic20'), ('3y', '80'), ('1n', 'c64')):
        d = Drive()
        d.put_seq(P('t'), text)
        mc = Machine(d)
        conv(mc, 't', 'p', 'dump', 'd', dopt=opt)
        want, _ = expect(text, 'p', 'd', dopt=opt)
        got = d.get(P('dump'))
        eq(got, want, 'dump ' + opt)
        check(d.files[P('dump')].type == 'PRG', 'a PRG file')
        m = convref.SCREENS[name]
        eq(got[:2], bytes([0, m.address >> 8]), 'its address')
        eq(len(got), 2 + m.cells * (2 if opt[1] == 'y' else 1), 'its size')
        if name == 'c64':
            # Top / x * 40 (wraps) / after the full row; down, right, right:
            # down; up, left: U; HOME: H, reversed rv; RETURN: n (on the x),
            # red, red; light blue, 5 left (to the row above): lb
            rows = [got[2 + r * 40:2 + r * 40 + 40] for r in range(25)]
            eq(rows[0][:4], bytes([0x48, 0x92, 0x96, 0x20]), 'HOME, then reversed')
            eq(rows[0][39], 0x0c, 'left from the first column: the row above')
            eq(rows[1], bytes([2, 0x12, 5, 4]) + bytes([0x18]) * 36, 'RETURN ended reverse; b on n')
            eq(rows[2][:6], bytes([1, 6, 20, 5, 18, 0x20]), 'the full row\'s RETURN only ended it')
            eq(rows[3][3:8], bytes([0x20, 0x20, 0x55, 0x20, 0x20]), 'up, left')
            eq(rows[4][1:7], bytes([0x20, 4, 15, 23, 14, 0x20]), 'down, right')
            check(rows[5:] == [bytes([0x20]) * 40] * 20, 'the rest blank')
        if opt == '1y':
            colours = got[1002:]
            eq(colours[0:4], bytes([14, 14, 14, 14]), 'light blue at first')
            eq(colours[40:44], bytes([14, 2, 2, 2]), 'red, and light blue')
            eq(colours[39], 14, 'light blue')
        if opt == '3y':
            colours = got[2002:]
            eq(colours[0], 0x8f, 'white, lower case set')
            check(all(a & 0x80 for a in colours), 'the lower case set everywhere')
    # CLR clears; text below the screen is too long
    d = Drive()
    d.put_seq(P('t'), P('gone') + bytes([0x93]) + P('kept'))
    mc = Machine(d)
    conv(mc, 't', 'p', 'dump', 'd', dopt='1n')
    eq(d.get(P('dump'))[2:8], bytes([11, 5, 16, 20, 0x20, 0x20]), 'CLR')
    for n, fits in ((25, True), (26, False)):
        text = P(('%-39s\n' % 'row') * (n - 1) + 'x' * 40 + '\n\n\n')
        d = Drive()
        d.put_seq(P('t'), text)
        d.put_seq(P('dump'), b'old')
        mc = Machine(d)
        conv(mc, 't', 'p', 'dump', 'd', dopt='1n', more='y', quit=False)
        if fits:
            want, _ = expect(text, 'p', 'd', dopt='1n')
            eq(d.get(P('dump')), want, 'a full screen fits')
            mc.keys('{ret}')
        else:
            check('too long for one screen.' in mc.text(), mc.text())
            eq(d.get(P('dump')), b'old', 'the old file kept')
            check(P('conv.tmp') not in d.files and not d.ch, 'nothing left behind')
        check(mc.done, 'quit %d' % n)
    check('! Commodore\n## c64 screen (commodore 64)' in mc.text(), mc.text())
    check('colour memory too (y/n)? n' in mc.text(), mc.text())


# ---------------------------------------------------------------- Sinclair
def t_zx81_and_zx80():
    """inverse video, block graphics, keywords and their blanks, numbers"""
    src = bytes([245, 11, 45, 42, 0x80 | 49, 0x80 | 49, 52, 11, 222, 236, 29, 28, 118,   # PRINT "HELlO" THEN GOTO 10
                 241, 38, 20, 126, 1, 2, 3, 4, 5, 29, 118,                           # LET A=[number]1
                 1, 2, 3, 0x80 | 1, 128, 0, 8, 0x80 | 9, 10, 118,                    # graphics
                 64, 196, 63, 217, 26, 195, 119, 112, 216, 37])                       # RND CODE Z OR ,? ** 9
    d = Drive()
    d.put_seq(P('zx'), src)
    mc = Machine(d)
    conv(mc, 'zx', 'z', 'out', 'p', sopt='1')
    want, _ = expect(src, 'z', 'p', sopt='1')
    eq(d.get(P('out')), want, 'zx81 read')
    t = want.split(b'\r')
    eq(t[0], P('PRINT "HE') + bytes([0x12, 0xcc, 0xcc, 0x92]) + P('O" THEN GOTO 10'), 'keywords')
    eq(t[1], P('LET A=1'), 'a number skipped')
    eq(t[2], bytes([0xbe, 0xbc, 0x12, 0xa2, 0xbe, 0x20, 0x92, 0x20, 0xa6, 0x12, 0xa8, 0x92, 0xa6]),
       'graphics')
    eq(t[3], P('RNDCODE Z OR ,?**9'), 'functions, operators')
    mc = Machine(d)
    conv(mc, 'out', 'p', 'again', 'z', dopt='1')
    want2, _ = expect(want, 'p', 'z', dopt='1')
    eq(d.get(P('again')), want2, 'zx81 written')
    eq(want2[:6], bytes([53, 55, 46, 51, 57, 0]), 'the keywords as letters')
    # the ZX80: other codes
    src = bytes([244, 1, 13, 12, 212, 0x80 | 2, 3, 7, 118, 250, 38, 227, 28, 213, 230, 241, 219, 38])
    d.put_seq(P('zx80'), src)
    mc = Machine(d)
    conv(mc, 'zx80', 'z', 'out80', 'p', sopt='2')
    want, _ = expect(src, 'z', 'p', sopt='2')
    eq(d.get(P('out80')), want, 'zx80 read')
    eq(want, P('PRINT "$\\"') + bytes([0x12, 0xa1, 0x92, 0xa2, 0xac]) + b'\r'
       + P('IF A=0 THEN LIST ?NOT A'), 'zx80 characters and keywords')
    # written: small letters as capitals, what the ZX lacks as "?"
    text = P('Hi! [a] {b} 5% @home\n') + bytes([0x12, 0x20, 0xa1, 0x92, 0xbf, 0xa6, 0x05]) + P('x')
    for opt in '12':
        d.put_seq(P('t'), text)
        mc = Machine(d)
        conv(mc, 't', 'p', 'z' + opt, 'z', dopt=opt)
        want, _ = expect(text, 'p', 'z', dopt=opt)
        eq(d.get(P('z' + opt)), want, 'written ' + opt)
        back = convref.read_zx(want, {'zx': OPTION_NAMES['z'][opt]})
        eq(back, P('HI? ?A? ?B? 5? ?HOME\n') + bytes([0x12, 0x20, 0xa1, 0x92, 0xbf, 0xa6, 0xd8]),
           'what it is ' + opt)
    check('! Sinclair\n## zx80' in mc.text(), mc.text())


def t_spectrum():
    """controls and their numbers, keywords, graphics, the pound sign"""
    src = (bytes([0xf5, 0x22]) + b'Hi' + bytes([0x22, 0x3b, 0xac]) + b'1,2' + bytes([0xcb, 0xec]) + b'10\r\n'
           + bytes([0x10, 2]) + b'red' + bytes([0x11, 5, 0x14, 1]) + b'inv' + bytes([0x82, 0x85, 0x14, 0])
           + bytes([0x8f, 0x60, 0x7f, 0x5e, 0x90, 0x16, 1, 2, 0x17, 3, 0]) + b'x\r'
           + bytes([0xa5, 0xa7, 0xb2]) + b'x' + bytes([0xc5, 0xc7, 0xd3]) + b'4\n'
           + b'a\tb' + bytes([0x0e, 1, 2, 3, 4, 5, 0x10, 9, 0x14]))
    d = Drive()
    d.put_seq(P('sp'), src)
    mc = Machine(d)
    conv(mc, 'sp', 'z', 'out', 'p', sopt='3')
    want, _ = expect(src, 'z', 'p', sopt='3')
    eq(d.get(P('out')), want, 'spectrum read')
    t = want.split(b'\r')
    eq(t[0], P('PRINT "') + bytes([0xc8, 0x49]) + P('";AT 1,2 THEN GO TO 10'), 'keywords')
    eq(t[1], bytes([0x1c]) + P('red') + bytes([0x12]) + P('inv') + bytes([0xbe, 0x92, 0xa1, 0x12, 0x20])
       + bytes([0x92, 0x5c, 0x3f, 0x5e, 0x3f]) + P('x'), 'ink, inverse, graphics, pound')
    eq(t[2], P('RNDPISIN x OR <= OPEN #4'), 'keywords and their blanks')
    eq(t[3], P('a       b'), 'a tab')
    mc = Machine(d)
    conv(mc, 'out', 'p', 'again', 'z', dopt='3')
    want2, _ = expect(want, 'p', 'z', dopt='3')
    eq(d.get(P('again')), want2, 'spectrum written')
    eq(want2.split(b'\r')[1], bytes([0x10, 2]) + b'red' + bytes([0x14, 1]) + b'inv'
       + bytes([0x82, 0x14, 0, 0x8a, 0x14, 1, 0x20, 0x14, 0, 0x60]) + b'?^?x', 'ink, inverse, pound')
    text = P('a`b') + bytes([0x12]) + P('r') + b'\r' + P('n')
    d.put_seq(P('t'), text)
    mc = Machine(d)
    conv(mc, 't', 'p', 'sp2', 'z', dopt='3')
    eq(d.get(P('sp2')), b'a?b' + bytes([0x14, 1]) + b'r' + bytes([0x14, 0]) + b'\rn',
       'INVERSE ends with the line')


def t_tasword():
    """64-character lines, cut at a blank; 320 at most"""
    src = (b'First line'.ljust(64) + b' ' * 64 + b'Third'.ljust(64) + b'x' * 64
           + b' ' * 64 + b' ' * 64 + b'short')
    d = Drive()
    d.put_seq(P('tw'), src)
    mc = Machine(d)
    conv(mc, 'tw', 'z', 'out', 'p', sopt='4')
    want, _ = expect(src, 'z', 'p', sopt='4')
    eq(d.get(P('out')), want, 'tasword read')
    eq(want, P('First line\n\nThird\n' + 'x' * 64 + '\n\n\nshort\n'), 'lines')
    d.put_seq(P('tw2'), b'End'.ljust(64) + b' ' * 128)
    mc = Machine(d)
    conv(mc, 'tw2', 'z', 'out2', 'p', sopt='4')
    eq(d.get(P('out2')), P('End\n'), 'blank lines at the end dropped')
    text = P(' '.join(['word'] * 30) + '\n' + 'y' * 70 + '\n' + 'z' * 64 + ' tail\n\nlast')
    d.put_seq(P('t'), text)
    mc = Machine(d)
    conv(mc, 't', 'p', 'tw3', 'z', dopt='4')
    want, _ = expect(text, 'p', 'z', dopt='4')
    got = d.get(P('tw3'))
    eq(got, want, 'tasword written')
    lines = [got[i:i + 64] for i in range(0, len(got), 64)]
    eq(len(got) % 64, 0, 'whole lines')
    eq(lines[0], b' '.join([b'word'] * 13), 'cut at the last blank')
    eq(lines[2].rstrip(), b' '.join([b'word'] * 4), 'the rest of the line')
    eq(lines[3], b'y' * 64, 'cut where there is none')
    eq(lines[5], b'z' * 64, 'the blank at the cut dropped')
    eq([l.rstrip() for l in lines[6:]], [b'tail', b'', b'last'], 'the rest')
    for n, fits in ((320, True), (321, False)):
        text = P('line\n' * n)
        d = Drive()
        d.put_seq(P('t'), text)
        mc = Machine(d)
        conv(mc, 't', 'p', 'tw', 'z', dopt='4', quit=False)
        if fits:
            eq(len(d.get(P('tw'))), 320 * 64, '320 lines fit')
            mc.keys('{ret}')
        else:
            check('too long for tasword: at most' in mc.text(), mc.text())
            check(P('tw') not in d.files and P('conv.tmp') not in d.files and not d.ch, 'nothing made')
        check(mc.done, 'quit %d' % n)


# ---------------------------------------------------------------- Amiga
def iff(form, *chunks):
    """an IFF FORM of the chunks (ID, data), each padded to even"""
    body = b''.join(cid + len(data).to_bytes(4, 'big') + data + (b'\0' if len(data) & 1 else b'')
                    for cid, data in chunks)
    return b'FORM' + (4 + len(body)).to_bytes(4, 'big') + form + body


def t_amiga():
    """IFF FTXT read and written; plain text; the menu three deep"""
    src = iff(b'FTXT', (b'FONS', b'\x01\x00\x00\x00topaz\x00'),
              (b'CHRS', b'Plain \x9b1mbold\x9b0m text\nline 2 \x1b(Bend\n'),
              (b'FORM', b'ILBMxxxxx'),
              (b'CHRS', b'\x90dcs\x9c\x8e#\xa3\xa0\xe9\r\x01\tz\n'))
    d = Drive()
    d.put_seq(P('doc.iff'), src)
    mc = Machine(d)
    conv(mc, 'doc.iff', 'f', 'out', 'p')
    want, _ = expect(src, 'f', 'p')
    eq(d.get(P('out')), want, 'ftxt read')
    eq(want, P('Plain bold text\nline 2 end\n?\\ ?z\n'), 'only the text')
    check('! Commodore\n!! Amiga\n### iff ftxt (formatted text)' in mc.text(), mc.text())
    mc = Machine(d)
    conv(mc, 'out', 'p', 'again.iff', 'f')
    want, _ = expect(d.get(P('out')), 'p', 'f')
    got = d.get(P('again.iff'))
    eq(got, want, 'ftxt written')
    n = int.from_bytes(got[16:20], 'big')
    eq((got[:4], got[8:16], int.from_bytes(got[4:8], 'big'), len(got)),
       (b'FORM', b'FTXTCHRS', len(got) - 8, 20 + n + (n & 1)), 'its lengths')
    # (CBM DOS keeps no empty SEQ file: the shortest is one byte)
    for text in (P('odd'), P('even'), P('\n')):
        d.put_seq(P('t'), text)
        d.files.pop(P('t.iff'), None)
        mc = Machine(d)
        conv(mc, 't', 'p', 't.iff', 'f')
        eq(d.get(P('t.iff')), expect(text, 'p', 'f')[0], 'padded: %r' % text)
    # not IFF FTXT: said so, nothing made
    for bad in (b'plain text\n', iff(b'ILBM', (b'BMHD', b'12345'))):
        d.put_seq(P('bad'), bad)
        mc = Machine(d)
        conv(mc, 'bad', 'f', 'x', 'p', quit=False)
        check('not an iff ftxt file.' in mc.text(), mc.text())
        check(P('x') not in d.files and P('conv.tmp') not in d.files, 'nothing made')
        if not mc.done:
            mc.keys('{ret}')
        check(mc.done, 'quit')
    # the menu: Commodore opens, the Amiga inside it, closing one at a time
    mc = Machine(d)
    mc.run('conv', 'out{ret}{down}{down}{down}{down}{ret}{up}{ret}')
    scr = plain_screen(mc)
    check('! Commodore\n## speedscript\n## geowrite\n## c64 screen (commodore 64)\n'
          '## vic-20 screen (vc-20, vic-1001)\n## 80 column screen (pet, c128 vdc)\n'
          '!! Amiga\n### plain text (latin-1)\n### iff ftxt (formatted text)\n# cp/m' in scr, scr)
    eq(bar_line(mc), '### plain text (latin-1)', 'the bar three deep')
    mc.keys('{left}')
    eq(bar_line(mc), '!! Amiga', 'the Amiga closes')
    mc.keys('{left}')
    eq(bar_line(mc), '! Commodore', 'then Commodore')
    check('## ' not in plain_screen(mc), 'all closed')


# ---------------------------------------------------------------- files and places
def t_places_and_drives():
    d, d9 = Drive(8), Drive(9)
    d.mkdir(P('in'))
    d9.mkdir(P('out'))
    d.put_seq(P('a'), P('one\n'), path=P('in'))
    # the target goes next to the source unless told otherwise
    mc = Machine(d, more=(d9,))
    conv(mc, '//in/:a', 'p', 'b', 'a', dopt='2')
    eq(d.get(P('b'), path=P('in')), b'one\n', 'next to the source')
    # another drive and folder
    mc = Machine(d, more=(d9,))
    conv(mc, '//in/:a', 'p', '#9 //out/:c', 'a', dopt='3')
    eq(d9.get(P('c'), path=P('out')), b'one\r', 'on drive 9')
    check(not d.ch and not d9.ch, 'closed')
    # a source on drive 9, the target on 8
    mc = Machine(d, more=(d9,))
    conv(mc, '#9 //out/:c', 'a', '#8 x', 'p')
    eq(d.get(P('x')), P('one\r'), 'from drive 9')
    # @ commands at "to file:"; a name without a path still goes next to
    # a source that has one
    mc = Machine(d, more=(d9,))
    mc.run('conv', '//in/:a{ret}' + answers('p') + '@md:new{ret}//new/:y{ret}' + answers('a', '1'))
    check('00,ok' in mc.screen().lower(), mc.screen())
    eq(d.get(P('y'), path=P('new')), b'one\r\n', 'made in the new folder')
    mc.keys('//in/:a{ret}' + answers('p') + '@cd:new{ret}z{ret}' + answers('a', '2') + '{ret}')
    check(mc.done, 'done')
    eq(d.get(P('z'), path=P('in')), b'one\n', 'next to the source, which has a path')
    # a source without a path is looked for in the current folder; so are
    # the modules, which are not there: CONV asks where they are
    d.put_seq(P('r'), P('root\n'), path=P('new'))
    mc = Machine(d, more=(d9,))
    conv(mc, 'r', 'p', 's', 'a', dopt='3', more='//:{ret}')
    check("conv.w.ascii not found on drive 8." in mc.text(), mc.text())
    eq(d.get(P('s'), path=P('new')), b'root\r', 'in the current folder (new)')


def t_replace_keep_and_caches():
    d = Drive()
    d.put_seq(P('src'), P('new text\n'))
    d.put_seq(P('dst'), P('old text\n'))
    mc = Machine(d)
    conv(mc, 'src', 'p', 'dst', 'p', more='n', quit=False)
    check('dst exists.' in mc.text() and 'replace it (y/n)? n' in mc.text(), mc.text())
    check('to file:' in mc.screen().split('\n')[-1] or 'to file:' in mc.screen(), 'asked again')
    mc.keys('{esc}{esc}')
    eq(d.get(P('dst')), P('old text\n'), 'kept')
    # replaced; its clean vi64 cache goes too
    doc(d, 'dst', 'old text\n')
    check(P('dst.vr') in d.files, 'a cache')
    mc = Machine(d)
    conv(mc, 'src', 'p', 'dst', 'p', more='y')
    eq(d.get(P('dst')), P('new text\n'), 'replaced')
    check(P('dst.vr') not in d.files, 'its clean cache deleted')
    # unsaved edits in the target or the source stop it
    e = Ed(d, reu=None)
    e.open('dst')
    e.keys('ix{esc}:q!{ret}')
    mc = Machine(d)
    conv(mc, 'src', 'p', 'dst', 'p', quit=False)
    check('vi64 has unsaved edits in:' in mc.text(), mc.text())
    mc.keys('{esc}{ret}')
    check(mc.done, 'quit')
    eq(d.get(P('dst')), P('new text\n'), 'untouched')
    mc = Machine(d)
    mc.run('conv', 'dst{ret}')
    check('vi64 has unsaved edits in:' in mc.text(), 'the source too: ' + mc.text())
    mc.keys('{ret}')
    check(mc.done, 'quit')
    # in place: the file becomes its own conversion
    d = Drive()
    d.put_seq(P('f'), P('Abc\n'))
    mc = Machine(d)
    conv(mc, 'f', 'p', 'f', 'a', dopt='1', more='y')
    eq(d.get(P('f')), b'Abc\r\n', 'converted in place')


def t_prompts():
    """the menu: a tree; the cursor keys, letters, RETURN, back"""
    d = Drive()
    d.put_seq(P('s'), P('x\n'))
    mc = Machine(d)
    mc.run('conv', 'nofile{ret}')
    check('62,file not found' in mc.screen().lower(), mc.screen())
    mc.keys('s{ret}')
    scr = plain_screen(mc)
    check('from file: s\n# petscii (cbm ascii)\n! Acorn\n! Apple\n# atari (atascii)\n'
          '! Commodore\n# cp/m\n# dec (digital)\n! IBM\n! Sinclair\n! Teletype\n# unix\n' in scr, scr)
    eq(bar_line(mc), '# petscii (cbm ascii)', 'the bar on the first')
    mc.keys('x')                                 # no line starts with x
    eq(bar_line(mc), '# petscii (cbm ascii)', 'the bar stays')
    mc.keys('{up}')                              # from the first to the last
    eq(bar_line(mc), '# unix', 'up from the first')
    mc.keys('{down}')
    eq(bar_line(mc), '# petscii (cbm ascii)', 'down from the last')
    mc.keys('a')
    eq(bar_line(mc), '! Acorn', 'a letter')
    mc.keys('aA')                                # again, and with SHIFT
    eq(bar_line(mc), '# atari (atascii)', 'the next with that letter')
    mc.keys('{esc}')                             # back to the file
    check(mc.screen().rstrip().endswith('from file:'), mc.screen())
    mc.keys('s{ret}{right}')                     # CRSR RIGHT chooses too
    check('from file: s\n# petscii (cbm ascii)\nto file:' in plain_screen(mc), plain_screen(mc))
    mc.keys('{ret}')                             # empty: back to the source
    check(mc.text().rstrip().endswith('from file:'), mc.text()[-80:])
    mc.keys('s{ret}{ret}t{ret}i{ret}')           # IBM opens
    scr = plain_screen(mc)
    check('! IBM\n## pc (ms-dos, pc-dos)\n## ebcdic lines (cp037)\n'
          '## ebcdic cards (punched cards)\n! Sinclair' in scr, scr)
    eq(bar_line(mc), '## pc (ms-dos, pc-dos)', 'the bar on its first format')
    mc.keys('{left}')                            # it closes
    eq(bar_line(mc), '! IBM', 'the bar on it again')
    check('## ' not in mc.screen(), 'closed')
    mc.keys('{right}{up}')                       # open again; up from the first format
    eq(bar_line(mc), '## ebcdic cards (punched cards)', 'round to the last')
    mc.keys('{ret}')
    check('to file: t\n! IBM\n## ebcdic cards (punched cards)\nconverting' in plain_screen(mc),
          plain_screen(mc))
    check(mc.done is False and d.get(P('t')) == bytes([0xa7]) + bytes([0x40]) * 79, 'cards')
    mc.keys('{ret}')
    check(mc.done, 'quit')
    check(not d.ch, 'closed')
    for line in mc.text().split('\n'):
        check(len(line) < 40, 'a line of 40 characters: %r' % line)
    # RUN/STOP leaves the menu, as the back-arrow does from the systems
    mc = Machine(d)
    mc.run('conv', 's{ret}{down}{ret}{$03}')
    check(mc.text().rstrip().endswith('from file:'), mc.text()[-80:])
    check(not any(m & 0x80 for m in mc.m.mem[0x400:0x7e8]), 'the menu is gone')


def t_systems():
    """the system decides: line ends, and where Acorn's pound sign is"""
    text = P('Fee \\5\n') + bytes([0xc0]) + P('x\n')     # a pound sign, a grave accent
    d = Drive()
    d.put_seq(P('t'), text)
    for name, keys, want in (('bbc', answers('a', '4'), b'Fee `5\r?x\r'),
                             ('riscos', answers('a', '5'), b'Fee \xa35\n`x\n'),
                             ('mac', answers('a', '3'), b'Fee \\5\r`x\r'),
                             ('dec', menu_keys(6), b'Fee \\5\r\n`x\r\n'),
                             ('amiga', menu_keys(*AMIGA_TEXT), b'Fee \xa35\n`x\n'),
                             ('pc', answers('a', '1'), b'Fee \\5\r\n`x\r\n'),
                             ('unix', answers('a', '2'), b'Fee \\5\n`x\n')):
        mc = Machine(d)
        mc.run('conv', 't{ret}' + answers('p') + 'o' + name + '{ret}' + keys)
        if not mc.done:
            mc.keys('{ret}')
        eq(d.get(P('o' + name)), want, 'written for ' + name)
    # read: LF CR is one line end anywhere; the BBC's $60 and Latin-1's $a3
    for name, data, answer, want in (
            ('bbc', b'1 `\n\r2 \\\n\r\n\r3', '4', P('1 \\\n2 \\\n\n3')),
            ('riscos', b'1 \xa3 \xa0\xe9`\n2', '5', P('1 \\  ?') + bytes([0xc0]) + P('\n2')),
            ('unix', b'1 `\n\r2\r\n\r\n3', '2', P('1 ') + bytes([0xc0]) + P('\n2\n\n3'))):
        d.put_seq(P(name), data)
        mc = Machine(d)
        mc.run('conv', name + '{ret}' + answers('a', answer) + 'p' + name + '{ret}' + answers('p'))
        if not mc.done:
            mc.keys('{ret}')
        eq(d.get(P('p' + name)), want, 'read as ' + name)
        eq(want, convref.read_ascii(data, opts('a', answer, False)), 'the reference agrees: ' + name)


def t_stop_key():
    text = b''.join(P('line %d of some text\n' % i) for i in range(2000))
    d = Drive()
    d.put_seq(P('big'), text)
    d.put_seq(P('out'), b'old')
    mc = Machine(d)
    calls = [0]
    k = mc.m.k_stop
    def ks():
        calls[0] += 1
        if calls[0] == 60:
            mc.m.stop_pressed = True
        k()
    mc.m.k_stop = ks
    conv(mc, 'big', 'p', 'out', 'a', dopt='1', more='y', quit=False)
    check('stopped.' in mc.text(), mc.text()[-100:])
    check('out is unchanged.' in mc.text(), mc.text()[-100:])
    check(mc.done, 'left')
    eq(d.get(P('out')), b'old', 'unchanged')
    check(P('conv.tmp') not in d.files, 'conv.tmp deleted')
    check(not d.ch, 'closed')


def t_big_files():
    """more than the 8 KB buffers, both ways"""
    rnd = random.Random(7)
    text = b''.join(P(' '.join(rnd.choice(['alpha', 'Beta', 'gamma', '12', '(x)', 'q?'])
                                for _ in range(rnd.randrange(0, 30))) + '\n') for _ in range(400))
    check(20000 < len(text) < convref.SS_MAX, 'between the buffers and SpeedScript: %d' % len(text))
    d = Drive()
    d.put_seq(P('big'), text)
    for fmt, opt in (('a', '1'), ('b', '2'), ('e', '2'), ('s', ''), ('g', ''), ('f', '')):
        name = 'big.' + fmt
        mc = Machine(d)
        conv(mc, 'big', 'p', name, fmt, dopt=opt)
        want, _ = expect(text, 'p', fmt, dopt=opt, name=P(name))
        eq(d.get(P(name)), want, 'big ' + fmt)
        mc = Machine(d)
        conv(mc, name, fmt, name + 'p', 'p', sopt=opt if fmt in 'be' else '')
        want2, _ = expect(want, fmt, 'p', sopt=opt if fmt in 'be' else '')
        eq(d.get(P(name + 'p')), want2, 'big back from ' + fmt)


def t_tables_agree():
    """the tables in the program and its modules are convref's"""
    from harness import load_syms

    def at(prog, name, n):
        sym = load_syms(prog)
        prg = open(os.path.join(OUT, prog + '.prg'), 'rb').read()
        a = sym[name] - (prg[0] | prg[1] << 8) + 2
        return prg[a:a + n]
    eq(at('conv', 'pet_to_ascii', 256), convref.PET_TO_ASCII, 'pet_to_ascii')
    eq(at('conv', 'ascii_to_pet', 128), convref.ASCII_TO_PET, 'ascii_to_pet')
    eq(at('conv.r.ebcdic', 'ebcdic_to_ascii', 256), convref.EBCDIC_TO_ASCII, 'ebcdic_to_ascii')
    eq(at('conv.w.ebcdic', 'ascii_to_ebcdic', 128), convref.ASCII_TO_EBCDIC, 'ascii_to_ebcdic')
    eq(at('conv.w.geowrite', 'geo_info_block', 254), convref.info_block(), 'info block')
    eq(at('conv.w.geowrite', 'geo_page_header', 31), convref.PAGE_HEADER, 'page header')
    eq(at('conv.r.atascii', 'atascii_to_ascii', 128), convref.ATASCII_TO_ASCII, 'atascii_to_ascii')
    eq(at('conv.w.atascii', 'ascii_to_atascii', 128), convref.ASCII_TO_ATASCII, 'ascii_to_atascii')
    eq(at('conv.w.baudot', 'ascii_to_baudot_ustty', 128), bytes(convref.baudot_encoder('ustty')), 'baudot')
    geo = load_syms('conv.w.geowrite')
    ss = load_syms('conv.w.speedscr')
    for name, v, syms in (('GEO_PAGES', convref.GEO_PAGES, geo), ('GEO_TEXT_MAX', convref.GEO_TEXT_MAX, geo),
                          ('GEO_LINES', convref.GEO_LINES, geo), ('GEO_LINE_CHARS', convref.GEO_LINE_CHARS, geo),
                          ('SS_MAX', convref.SS_MAX, ss), ('SS_LOAD', convref.SS_LOAD, ss)):
        eq(syms[name], v, name)
    attrs = bytes(convref.screen_attr(k, n) for k in convref.SCREEN_KINDS for n in range(16))
    eq(at('conv.w.screen', 'screen_attrs', 48), attrs, 'screen_attrs')
    eq(at('conv.r.screen', 'vdc_to_vic', 16), convref.VDC_TO_VIC, 'vdc_to_vic')
    eq(at('conv.r.zx81', 'zx80_chars', 64), bytes(convref.ZX80_CHARS), 'zx80_chars')
    eq(at('conv.w.zx81', 'ascii_to_zx81', 96), convref.ZX81_ENCODER[0], 'ascii_to_zx81')
    eq(at('conv.w.zx81', 'pattern_zx80', 16), convref.ZX80_ENCODER[1], 'pattern_zx80')
    eq(at('conv.r.spectrum', 'pattern_pet', 16), bytes(c for c, r in convref.PATTERN_PET), 'pattern_pet')
    sp = load_syms('conv.w.spectrum')
    for name, v in (('TASWORD_LINES', convref.TASWORD_LINES), ('TASWORD_WIDTH', convref.TASWORD_WIDTH)):
        eq(sp[name], v, name)


# ---------------------------------------------------------------- modules
def t_modules_loaded_as_needed():
    """only the formats' modules are loaded, and only once while they stay"""
    d = Drive()
    d.put_seq(P('t'), P('Some text\n'))
    mc = Machine(d)
    conv(mc, 't', 'p', 'a1', 'a', dopt='1', quit=False)
    eq(loads(d), [P('conv.w.ascii')], 'PETSCII needs no module')
    d.log.clear()
    mc.keys('t{ret}' + answers('p') + 'a2{ret}' + answers('a', '2'))  # the same formats again
    eq(loads(d), [], 'still in memory')
    mc.keys('a1{ret}' + answers('a', '1') + 'e1{ret}' + answers('e', '2'))
    eq(loads(d), [P('conv.r.ascii'), P('conv.w.ebcdic')], 'two new ones')
    d.log.clear()
    mc.keys('e1{ret}' + answers('e', '1') + 'g{ret}' + answers('g'))  # EBCDIC lines -> geoWrite
    eq(loads(d), [P('conv.r.ebcdic'), P('conv.w.geowrite')], 'the reader is replaced')
    mc.keys('{ret}')
    check(mc.done and not d.ch, 'done, closed')
    eq(d.get(P('g')), expect(d.get(P('e1')), 'e', 'g', sopt='1', name=P('g'))[0], 'converted')
    eq(mc.m.mem[1], 0x37, "BASIC's ROM back after quitting")


def t_modules_elsewhere():
    """modules not on the drive: CONV asks where they are, and remembers"""
    d = Drive(modules=False)
    d9 = Drive(9)
    d9.mkdir(P('tools'))
    for name, f in module_files().items():
        d9.dirs[P('tools')][name] = f
    d.put_seq(P('t'), P('Text\n'))
    mc = Machine(d, more=(d9,))
    conv(mc, 't', 'p', 'x', 'a', dopt='2', quit=False)
    check('conv.w.ascii not found on drive 8.' in mc.text(), mc.text())
    check(mc.screen().rstrip().endswith("conv's modules are on:"), mc.screen())
    mc.keys('#9 notaplace{ret}')                 # a name, not a place
    check('a drive or place, such as #9 //tools/:' in mc.text(), mc.text())
    mc.keys('#9 //nothere/:{ret}')              # a place without them
    check('conv.w.ascii not found on drive 9.' in mc.text(), mc.text())
    mc.keys('#9 //tools/:{ret}')
    eq(d.get(P('x')), b'Text\n', 'converted with the module from drive 9')
    check(P('//tools/:conv.w.ascii') in loads(d9), loads(d9))
    mc.keys('{ret}')
    check(mc.done, 'quit')
    # the next run finds them at once (kept under the KERNAL)
    mc.run('conv', 'x{ret}' + answers('a', '1') + 'y{ret}' + answers('e', '1'))
    check('not found' not in mc.text(), mc.text())
    eq(d.get(P('y')), convref.convert(b'Text\n', 'a', 'e'), 'converted again')
    mc.keys('{ret}')
    # giving up goes back to the first question
    mc.run('conv', 'x{ret}' + answers('a', '1') + 'z{ret}' + answers('c'))
    check(P('//tools/:conv.r.ascii') in loads(d9), 'loaded from the place kept')
    d9.dirs[P('tools')].clear()
    mc.keys('{ret}')
    mc.run('conv', 'x{ret}' + answers('b', '1') + 'z2{ret}' + answers('c'))  # conv.r.baudot is gone now
    check("conv's modules are on:" in mc.screen(), mc.screen())
    mc.keys('{esc}')
    check(mc.screen().rstrip().endswith('from file:'), mc.screen())
    check(P('z2') not in d.files, 'nothing made')
    mc.keys('{ret}')
    check(mc.done and not d.ch and not d9.ch, 'quit, closed')


def t_module_for_another_conv():
    """a module made for another CONV is not used"""
    d = Drive()
    f = d.files[P('conv.w.ascii')]
    d.files[P('conv.w.ascii')] = DFile('PRG', f.data[:4] + bytes([f.data[4] ^ 1]) + f.data[5:])
    d.mkdir(P('good'))
    d.dirs[P('good')][P('conv.w.ascii')] = f
    d.put_seq(P('t'), P('Text\n'))
    mc = Machine(d)
    conv(mc, 't', 'p', 'x', 'a', dopt='2', quit=False)
    check('conv.w.ascii is not for this conv.' in mc.text(), mc.text())
    mc.keys('//good/:{ret}')
    eq(d.get(P('x')), b'Text\n', 'converted with the right one')
    mc.keys('{ret}')
    check(mc.done, 'quit')


ALL = [v for k, v in sorted(globals().items()) if k.startswith('t_')]
if __name__ == '__main__':
    sel = sys.argv[1:]
    for t in ALL:
        if sel and not any(s in t.__name__ for s in sel):
            continue
        print(t.__name__)
        t()
    print('FAILURES: %d' % len(FAILS) if FAILS else 'all passed')
    sys.exit(1 if FAILS else 0)
