#!/usr/bin/env python3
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

"""convref - what CONV does, in Python: the reference its tests compare
against, and the source of its character tables.

Every conversion goes through PETSCII, as vi64 keeps text: a reader turns
the source file into PETSCII characters (RETURN, 13, ends a line), and a
writer turns those into the target format.

Usage: convref.py --asm src/tools     write conv_tables.asm (the core's
                                      tables) and conv/NAME_tables.asm
                                      (the modules')
       convref.py --check src/tools   exit 1 if any of them is not so
"""
import sys, unicodedata

CR = 0x0d
TAB = 0x09
LF = 0x0a
RVS_ON, RVS_OFF = 0x12, 0x92
QUESTION = 0x3f
TAB_WIDTH = 8


class ConvError(Exception):
    pass


# ---------------------------------------------------------------- PETSCII and ASCII
def norm_pet(c):
    """the usual code of a PETSCII character: $60-$7f are $c0-$df again,
    $e0-$fe are $a0-$be, and $ff (pi) is $de"""
    if 0x60 <= c <= 0x7f:
        return c + 0x60
    if 0xe0 <= c <= 0xfe:
        return c - 0x40
    if c == 0xff:
        return 0xde
    return c


# ASCII characters PETSCII has no key for, and the graphics that stand in
# for them (each way, so ASCII text comes back unchanged)
STAND_INS = {0x5f: 0xa4,      # _  low line graphic
             0x60: 0xc0,      # `  horizontal line
             0x7b: 0xdb,      # {  cross
             0x7c: 0xdd,      # |  vertical line
             0x7d: 0xdc,      # }
             0x7e: 0xde}      # ~


def _pet_to_ascii(c):
    n = norm_pet(c)
    if n < 0x20 or 0x80 <= n < 0xa0:
        return 0                        # a control code: dropped
    if n <= 0x40:
        return n                        # blank, digits, punctuation, @
    if n <= 0x5a:
        return n + 0x20                 # a-z
    if n <= 0x5f:
        return n                        # [ \ (the pound sign) ] ^ (up arrow) _ (back arrow)
    if 0xc1 <= n <= 0xda:
        return n - 0x80                 # A-Z
    if n == 0xa0:
        return 0x20                     # shifted blank
    for a, p in STAND_INS.items():
        if p == n:
            return a
    return QUESTION                     # a graphic with no ASCII equivalent


def _ascii_to_pet(a):
    if a < 0x20 or a == 0x7f:
        return 0                        # a control code: dropped
    if 0x41 <= a <= 0x5a:
        return a + 0x80
    if 0x61 <= a <= 0x7a:
        return a - 0x20
    if a in STAND_INS:
        return STAND_INS[a]
    return a


PET_TO_ASCII = bytes(_pet_to_ascii(c) for c in range(256))
ASCII_TO_PET = bytes(_ascii_to_pet(a) for a in range(128))


class Emitter:
    """the PETSCII a reader produces, with the column of the line so far"""
    def __init__(self):
        self.out = bytearray()
        self.col = 0

    def emit(self, p):
        self.out.append(p)
        self.col = 0 if p == CR else (self.col + 1) & 0xff

    def tab(self):
        for _ in range(TAB_WIDTH - (self.col & (TAB_WIDTH - 1))):
            self.emit(0x20)


class TextIn:
    """ASCII-like input: CR, LF, CR LF and LF CR (the BBC Micro's) each end
    a line (CR LF CR LF is two line ends); TAB goes to the next column that
    is a multiple of 8; bytes from $80 up are UTF-8 (or Latin-1): a first
    byte ($c0-$ff) gives one '?', the others are dropped"""
    def __init__(self, e):
        self.e = e
        self.last = None                # the CR or LF that ended the line just before

    def put(self, a):
        e = self.e
        if a in (CR, LF):
            if self.last == (LF if a == CR else CR):
                self.last = None        # the second of a pair
            else:
                self.last = a
                e.emit(CR)
            return
        self.last = None
        if a == TAB:
            e.tab()
        elif a >= 0xc0:
            e.emit(QUESTION)
        elif a < 0x80 and ASCII_TO_PET[a]:
            e.emit(ASCII_TO_PET[a])


def read_petscii(data, opts):
    return bytes(data)


# Acorn's pound sign: the BBC Micro's is $60 (it has no grave accent),
# RISC OS is Latin-1 ($a3). Elsewhere PETSCII's pound sign is the backslash.
BBC_POUND, LATIN1_POUND, LATIN1_SPACE = 0x60, 0xa3, 0xa0
BACKSLASH = 0x5c


def read_ascii(data, opts):
    charset = opts.get('charset')
    e = Emitter()
    t = TextIn(e)
    for b in data:
        if charset == 'latin1' and b >= 0x80:
            b = {LATIN1_POUND: BACKSLASH, LATIN1_SPACE: 0x20}.get(b, QUESTION)
        elif charset == 'bbc' and b == BBC_POUND:
            b = BACKSLASH
        t.put(b)
    return bytes(e.out)


ASCII_EOL = {'crlf': b'\r\n', 'lf': b'\n', 'cr': b'\r'}


def write_ascii(pet, opts):
    eol = ASCII_EOL[opts.get('eol', 'crlf')]
    charset = opts.get('charset')
    out = bytearray()
    for p in pet:
        if p == CR:
            out += eol
            continue
        a = PET_TO_ASCII[p]
        if not a:
            continue
        if charset == 'bbc':
            a = {BBC_POUND: QUESTION, BACKSLASH: BBC_POUND}.get(a, a)
        elif charset == 'latin1' and a == BACKSLASH:
            a = LATIN1_POUND
        out.append(a)
    return bytes(out)


def write_petscii(pet, opts):
    return bytes(pet)


# ---------------------------------------------------------------- CP/M and Apple II
# CP/M: ASCII with CR LF, ended by ^Z and padded with ^Z to whole 128-byte
# records. Reading stops at the first ^Z, and bit 7 is cleared (WordStar
# sets it on some characters).
CPM_EOF = 0x1a
CPM_RECORD = 128
SEVEN_BITS = 0x7f


def read_cpm(data, opts):
    e = Emitter()
    t = TextIn(e)
    for b in data:
        if b == CPM_EOF:
            break
        t.put(b & SEVEN_BITS)
    return bytes(e.out)


def write_cpm(pet, opts):
    out = bytearray(write_ascii(pet, {'eol': 'crlf'}))
    out.append(CPM_EOF)
    out += bytes([CPM_EOF]) * (-len(out) % CPM_RECORD)
    return bytes(out)


# Apple II: ASCII with CR line ends; DOS 3.3 sets bit 7 of every byte,
# ProDOS leaves it clear. Reading clears it.
APPLE_HIGH = 0x80


def read_apple(data, opts):
    e = Emitter()
    t = TextIn(e)
    for b in data:
        t.put(b & SEVEN_BITS)
    return bytes(e.out)


def write_apple(pet, opts):
    hi = APPLE_HIGH if opts.get('apple', 'dos') == 'dos' else 0
    out = bytearray()
    for p in pet:
        if p == CR:
            out.append(CR | hi)
        elif PET_TO_ASCII[p]:
            out.append(PET_TO_ASCII[p] | hi)
    return bytes(out)


# ---------------------------------------------------------------- ATASCII (Atari 8-bit)
# ASCII from $20 to $5f, small letters, and |; EOL ($9b) ends a line,
# $7f is a TAB; bit 7 is inverse video, which is PETSCII's reverse (RVS
# ON/OFF) both ways. Atari's graphics ($00-$1a, $60, $7b) are read as "?";
# its screen and tab controls are dropped. What ATASCII lacks (` { } ~) is
# written as "?".
A_EOL = 0x9b
A_TAB = 0x7f
A_INVERSE = 0x80
A_CONTROLS = (0x9c, 0x9d, 0x9e, 0x9f, 0xfd, 0xfe, 0xff)   # lines, tabs, bell, characters


def _atascii_plain(c):
    return 0x20 <= c <= 0x5f or 0x61 <= c <= 0x7a or c == 0x7c


def _atascii_to_ascii(c):
    if _atascii_plain(c):
        return c
    if c == A_TAB:
        return TAB
    if 0x1b <= c <= 0x1f or c in (0x7d, 0x7e):
        return 0                        # escape, cursor moves, clear, backspace
    return QUESTION                     # a graphic


ATASCII_TO_ASCII = bytes(_atascii_to_ascii(c) for c in range(128))
ASCII_TO_ATASCII = bytes((a if _atascii_plain(a) else QUESTION) if 0x20 <= a < 0x7f else 0
                         for a in range(128))


def read_atascii(data, opts):
    e = Emitter()
    rvs = False
    for b in data:
        if b == A_EOL:
            if rvs:
                e.emit(RVS_OFF)
                rvs = False
            e.emit(CR)
            continue
        if b in A_CONTROLS:
            continue
        a = ATASCII_TO_ASCII[b & SEVEN_BITS]
        if not a:
            continue
        inverse = bool(b & A_INVERSE)
        if inverse != rvs:
            e.emit(RVS_ON if inverse else RVS_OFF)
            rvs = inverse
        if a == TAB:
            e.tab()
        else:
            e.emit(ASCII_TO_PET[a])
    if rvs:
        e.emit(RVS_OFF)
    return bytes(e.out)


def write_atascii(pet, opts):
    out = bytearray()
    rvs = False
    for p in pet:
        if p == CR:
            out.append(A_EOL)
            rvs = False
        elif p == RVS_ON:
            rvs = True
        elif p == RVS_OFF:
            rvs = False
        elif PET_TO_ASCII[p]:
            out.append(ASCII_TO_ATASCII[PET_TO_ASCII[p]] | (A_INVERSE if rvs else 0))
    return bytes(out)


# ---------------------------------------------------------------- Baudot (ITA2, US TTY)
B_NUL, B_LF, B_SPACE, B_CR, B_FIGS, B_LTRS = 0, 2, 4, 8, 27, 31
B_ASK = 25                              # '?' (figures)
LETTERS = {1: 'E', 3: 'A', 5: 'S', 6: 'I', 7: 'U', 9: 'D', 10: 'R', 11: 'J', 12: 'N',
           13: 'F', 14: 'C', 15: 'K', 16: 'T', 17: 'Z', 18: 'L', 19: 'W', 20: 'H',
           21: 'Y', 22: 'P', 23: 'Q', 24: 'O', 25: 'B', 26: 'G', 28: 'M', 29: 'X', 30: 'V'}
FIGURES_COMMON = {1: '3', 3: '-', 6: '8', 7: '7', 10: '4', 12: ',', 13: '!', 14: ':',
                  15: '(', 16: '5', 18: ')', 19: '2', 20: '#', 21: '6', 22: '0', 23: '1',
                  24: '9', 25: '?', 26: '&', 28: '.', 29: '/', 30: ';'}
# where the two differ: ITA2 has WRU (who are you) on D and the bell on J;
# US TTY has $ on D and the bell on S. Bells and WRU are dropped.
FIGURES = {'ita2': {**FIGURES_COMMON, 5: "'", 17: '+'},
           'ustty': {**FIGURES_COMMON, 9: '$', 11: "'", 17: '"'}}
SHIFT_LETTERS, SHIFT_FIGURES = 0x40, 0x80   # what a code needs, in the tables


def baudot_encoder(variant):
    enc = [0] * 128
    for code, ch in LETTERS.items():
        enc[ord(ch)] = code | SHIFT_LETTERS
        enc[ord(ch.lower())] = code | SHIFT_LETTERS
    for code, ch in FIGURES[variant].items():
        enc[ord(ch)] = code | SHIFT_FIGURES
    enc[0x20] = B_SPACE                 # a blank in either shift
    return enc


def read_baudot(data, opts):
    figs = FIGURES[opts.get('baudot', 'ita2')]
    e = Emitter()
    shift = B_LTRS
    for b in data:
        c = b & 31
        if c in (B_NUL, B_CR):
            continue                    # CR only returns the carriage
        if c in (B_LTRS, B_FIGS):
            shift = c
        elif c == B_LF:
            e.emit(CR)                  # the line feed ends the line
        elif c == B_SPACE:
            e.emit(0x20)
        else:
            ch = (LETTERS if shift == B_LTRS else figs).get(c)
            if ch:
                e.emit(ASCII_TO_PET[ord(ch)])
    return bytes(e.out)


def write_baudot(pet, opts):
    enc = baudot_encoder(opts.get('baudot', 'ita2'))
    out = bytearray([B_LTRS])
    shift = SHIFT_LETTERS
    for p in pet:
        if p == CR:
            out += bytes([B_CR, B_LF])
            continue
        a = PET_TO_ASCII[p]
        if not a:
            continue
        v = enc[a] or (B_ASK | SHIFT_FIGURES)
        need = v & (SHIFT_LETTERS | SHIFT_FIGURES)
        if need and need != shift:
            out.append(B_LTRS if need == SHIFT_LETTERS else B_FIGS)
            shift = need
        out.append(v & 31)
    return bytes(out)


# ---------------------------------------------------------------- EBCDIC (code page 037)
E_NL = 0x15
EBCDIC_RECORD = 80
E_SPACE = 0x40


def _ebcdic_to_ascii(b):
    if b in (E_NL, 0x25):
        return LF                       # NL and LF
    if b == 0x0d:
        return CR
    if b == 0x05:
        return TAB
    u = bytes([b]).decode('cp037')
    if 0x20 <= ord(u) < 0x7f:
        return ord(u)
    return 0 if unicodedata.category(u).startswith('C') else QUESTION


EBCDIC_TO_ASCII = bytes(_ebcdic_to_ascii(b) for b in range(256))
ASCII_TO_EBCDIC = bytes(chr(a).encode('cp037')[0] if 0x20 <= a < 0x7f else 0
                        for a in range(128))


def read_ebcdic(data, opts):
    e = Emitter()
    if opts.get('ebcdic', 'lines') == 'lines':
        t = TextIn(e)
        for b in data:
            t.put(EBCDIC_TO_ASCII[b])
        return bytes(e.out)
    # 80-byte records: each is a line, without its blanks at the end
    pos = blanks = 0
    for b in data:
        a = EBCDIC_TO_ASCII[b]
        if a == 0x20:
            blanks += 1
        elif a >= 0x20:
            for _ in range(blanks):
                e.emit(0x20)
            blanks = 0
            e.emit(ASCII_TO_PET[a])
        pos += 1
        if pos == EBCDIC_RECORD:
            e.emit(CR)
            pos = blanks = 0
    if pos:
        e.emit(CR)
    return bytes(e.out)


def write_ebcdic(pet, opts):
    out = bytearray()
    records = opts.get('ebcdic', 'lines') == 'records'
    col = 0
    for p in pet:
        if p == CR:
            if records:
                out += bytes([E_SPACE]) * (EBCDIC_RECORD - col)
                col = 0
            else:
                out.append(E_NL)
            continue
        a = PET_TO_ASCII[p]
        if not a:
            continue
        if records:
            if col == EBCDIC_RECORD:
                col = 0                 # a long line goes on in the next record
            col += 1
        out.append(ASCII_TO_EBCDIC[a])
    if records and col:
        out += bytes([E_SPACE]) * (EBCDIC_RECORD - col)
    return bytes(out)


# ---------------------------------------------------------------- SpeedScript
# SpeedScript keeps text as screen codes, RETURN as screen code 31 (shown
# as a back-arrow), and format commands with bit 7 set (shown reversed).
# It saves a PRG file from its text start ($2100 in version 3.2) and loads
# one at the cursor, whatever its load address. Its text area ends at
# $cf00, so a text can have at most 44,543 characters.
SS_LOAD = 0x2100
SS_TEXT_END = 0xcf00
SS_MAX = SS_TEXT_END - SS_LOAD - 1
RETCHAR = 31
SS_FORMAT = 0x80


def screen_to_pet(sc):
    """SpeedScript's INTOAS"""
    p = sc & 0x3f
    if sc & 0x40:
        p |= 0x80
    if not sc & 0x20:
        p |= 0x40
    return p


def pet_to_screen(n):
    """SpeedScript's ASTOIN, for a code from norm_pet"""
    return ((n & 0x80) >> 1) | (n & 0x3f)


def read_speedscript(data, opts):
    e = Emitter()
    rvs = False
    for b in data[2:]:
        if b == RETCHAR:
            if rvs:
                e.emit(RVS_OFF)
                rvs = False
            e.emit(CR)
            continue
        if b & SS_FORMAT:
            if not rvs:
                e.emit(RVS_ON)
                rvs = True
        elif rvs:
            e.emit(RVS_OFF)
            rvs = False
        e.emit(screen_to_pet(b & 0x7f))
    if rvs:
        e.emit(RVS_OFF)
    return bytes(e.out)


def write_speedscript(pet, opts):
    out = bytearray([SS_LOAD & 0xff, SS_LOAD >> 8])
    rvs = False
    for p in pet:
        if p == CR:
            out.append(RETCHAR)
            rvs = False
        elif p == RVS_ON:
            rvs = True
            continue
        elif p == RVS_OFF:
            rvs = False
            continue
        else:
            n = norm_pet(p)
            if n == 0xa0:
                n = 0x20
            if n < 0x20 or 0x80 <= n < 0xa0:
                continue
            if n == 0x5f:
                n = 0xa4                # the back-arrow would be a RETURN
            out.append(pet_to_screen(n) | (SS_FORMAT if rvs else 0))
        if len(out) - 2 > SS_MAX:
            raise ConvError('too big for speedscript')
    return bytes(out)


# ---------------------------------------------------------------- geoWrite
# A geoWrite document is a GEOS VLIR file: record N holds page N+1
# (61 pages at most), each page starts with a ruler escape (27 bytes) and
# a font escape (4 bytes), and the text is ASCII with RETURN (13) ending a
# paragraph. CONV writes it as a CVT file ("PRG formatted GEOS file
# V1.0", as Convert 2.5 makes them), which Convert turns into the document.
GEO_PAGES = 61
GEO_TEXT_MAX = 6000                     # text bytes on a page (geoWrite's buffer is 7000)
GEO_LINES = 50                          # lines on a page; geoWrite repaginates anyway
GEO_LINE_CHARS = 70                     # characters on a line of the 480-dot page
ESC_GRAPHICS, ESC_RULER, NEWCARDSET, PAGE_BREAK = 0x10, 0x11, 0x17, 0x0c
RIGHT_MARGIN = 479                      # the right edge of the regular page (480 dots)
SYSTEM_FONT = 9                         # font 0 (BSW), 9 point: (id << 6) | size
RULER = bytes([ESC_RULER, 0, 0, RIGHT_MARGIN & 0xff, RIGHT_MARGIN >> 8]
              + [RIGHT_MARGIN & 0xff, RIGHT_MARGIN >> 8] * 8
              + [0, 0, 0, 0, 0, 0])
CARDSET = bytes([NEWCARDSET, SYSTEM_FONT, 0, 0])
PAGE_HEADER = RULER + CARDSET
assert len(RULER) == 27 and len(PAGE_HEADER) == 31

BLOCK = 254                             # data bytes in a disk block
CVT_SIGNATURE = b'PRG formatted GEOS file V1.0'
CVT_SIGNATURE_AT = 30
GEOS_CLASS = b'Write Image V2.0'        # what geoWrite 2.1 names a new document
GEOS_PARENT = b'geoWrite    V2.1'
GEOS_DATE = (90, 1, 1, 12, 0)           # 1 January 1990, noon (no clock to read)
GEOS_DESCRIPTION = b'Made by CONV, part of vi64.'
GEOS_USR = 0x83
GEOS_VLIR = 1
GEOS_APPL_DATA = 7
GEOS_RECORDS = 127
PAGE_HEIGHT = 752                       # geoWrite's page height without a printer

# 24 x 21 pixels: a page of text
ICON_ROWS = [
    '111111111111111111000000',
    '100000000000000001100000',
    '100000000000000001010000',
    '100000000000000001001000',
    '100000000000000001111100',
    '100000000000000000000100',
    '101111111111111111110100',
    '100000000000000000000100',
    '101111111111111111110100',
    '100000000000000000000100',
    '101111111111110000000100',
    '100000000000000000000100',
    '101111111111111111110100',
    '100000000000000000000100',
    '101111111111111111110100',
    '100000000000000000000100',
    '101111111111111000000100',
    '100000000000000000000100',
    '100000000000000000000100',
    '111111111111111111111100',
    '000000000000000000000000']
ICON = bytes(int(r[i:i + 8], 2) for r in ICON_ROWS for i in (0, 8, 16))


def field(text, size):
    return text + bytes(size - len(text))


def info_block():
    """the INFO block of the document, bytes 2-255 of its sector"""
    b = bytes([3, 21, 0x80 | len(ICON)]) + ICON          # $02-$43
    b += bytes([GEOS_USR, GEOS_APPL_DATA, GEOS_VLIR])    # $44-$46
    b += bytes([0, 0, 0xff, 0xff, 0, 0])                 # $47-$4c: load, end, start
    b += field(GEOS_CLASS, 20)                           # $4d-$60
    b += bytes(20)                                       # $61-$74: author
    b += field(GEOS_PARENT, 20)                          # $75-$88
    b += bytes([1, 0, 0, 0, 0, 0, 0, PAGE_HEIGHT & 0xff, PAGE_HEIGHT >> 8])  # $89-$91
    b += bytes(0xa0 - 0x92)                              # $92-$9f
    b += field(GEOS_DESCRIPTION, 0x100 - 0xa0)           # $a0-$ff
    assert len(b) == BLOCK
    return b


def geos_name(pet_name):
    """the document's name: the file's, without '.cvt' at its end, in ASCII"""
    a = bytes(x for x in (PET_TO_ASCII[c] for c in pet_name) if x)
    if len(a) > 4 and a[-4:].lower() == b'.cvt':
        a = a[:-4]
    return a[:16] + b'\xa0' * (16 - len(a[:16]))


def dir_entry(pet_name, blocks):
    """bytes 2-31 of the directory entry"""
    b = bytes([GEOS_USR, 0, 0]) + geos_name(pet_name) + bytes([0, 0, GEOS_VLIR, GEOS_APPL_DATA])
    b += bytes(GEOS_DATE) + bytes([blocks & 0xff, blocks >> 8])
    assert len(b) == 30
    return b


class Pages:
    """PETSCII -> the text of the pages, a page at a time"""
    def __init__(self):
        self.pages = []
        self.cur = None
        self.col = self.lines = 0

    def new_page(self):
        if len(self.pages) == GEO_PAGES:
            raise ConvError('too long for geowrite')
        self.cur = bytearray(PAGE_HEADER)
        self.pages.append(self.cur)
        self.col = self.lines = 0

    def text_len(self):
        return len(self.cur) - len(PAGE_HEADER)

    def put_text(self, a):
        if self.cur is None:
            self.new_page()
        elif self.text_len() >= GEO_TEXT_MAX or self.lines >= GEO_LINES:
            self.new_page()
        self.cur.append(a)
        self.col += 1
        if self.col == GEO_LINE_CHARS:
            self.col = 0
            self.lines += 1

    def put_return(self):
        if self.cur is None or self.text_len() >= GEO_TEXT_MAX:
            self.new_page()
        self.cur.append(CR)
        self.col = 0
        self.lines += 1
        if self.lines >= GEO_LINES:
            self.cur = None


def geo_pages(pet):
    pg = Pages()
    for p in pet:
        if p == CR:
            pg.put_return()
        elif PET_TO_ASCII[p]:
            pg.put_text(PET_TO_ASCII[p])
    if not pg.pages:
        pg.new_page()
    return [bytes(x) for x in pg.pages]


def write_geowrite(pet, opts):
    """a CVT file of the document"""
    pages = geo_pages(pet)
    blocks = 2 + sum((len(p) + BLOCK - 1) // BLOCK for p in pages)
    out = bytearray(dir_entry(opts.get('name', b'DOC'), blocks))
    out += CVT_SIGNATURE
    out += bytes(BLOCK - len(out))
    out += info_block()
    table = bytearray()
    for i in range(GEOS_RECORDS):
        if i < len(pages):
            n = len(pages[i])
            table += bytes([(n - 1) // BLOCK + 1, (n - 1) % BLOCK + 2])
        else:
            table += bytes([0, 0xff])  # in use, empty: as geoWrite makes them
    out += table
    for p in pages:
        out += p + bytes(-len(p) % BLOCK)
    return bytes(out)


class PageText:
    """the text of geoWrite pages -> PETSCII"""
    V1_HEADER = 20
    SKIPS = {ESC_RULER: 27, NEWCARDSET: 4, ESC_GRAPHICS: 5, 0x08: 20, 0x18: 20, 0xf5: 11}

    def __init__(self, e):
        self.e = e

    def page(self, data):
        e = self.e
        skip = 0
        for i, b in enumerate(data):
            if skip:
                skip -= 1
            elif i == 0 and b == 0:
                skip = self.V1_HEADER - 1       # geoWrite 1.x: a 20-byte page header
            elif b in self.SKIPS:
                skip = self.SKIPS[b] - 1
            elif b == CR:
                e.emit(CR)
            elif b == PAGE_BREAK:
                if e.col:
                    e.emit(CR)
            elif b == TAB:
                e.tab()
            elif 0x20 <= b < 0x7f:
                e.emit(ASCII_TO_PET[b])


def read_cvt(data):
    """CVT file -> list of the page records' data"""
    if data[CVT_SIGNATURE_AT:CVT_SIGNATURE_AT + len(CVT_SIGNATURE)] != CVT_SIGNATURE:
        raise ConvError('not a geowrite document')
    if data[21] != GEOS_VLIR or data[BLOCK + 0x4d - 2:BLOCK + 0x4d - 2 + 13] != GEOS_CLASS[:13]:
        raise ConvError('not a geowrite document')
    table = data[2 * BLOCK:3 * BLOCK]
    pos = 3 * BLOCK
    pages = []
    for i in range(GEO_PAGES):
        a1, a2 = table[2 * i], table[2 * i + 1]
        if a1 == 0:
            break
        n = (a1 - 1) * BLOCK + a2 - 1
        pages.append(data[pos:pos + n])
        pos += a1 * BLOCK
    return pages


def read_vlir(index, sectors):
    """a real document: the index block's data (254 bytes, as reading the
    file gives it) and the disk's sectors {(t, s): 256 bytes}"""
    pages = []
    for i in range(GEO_PAGES):
        t, s = index[2 * i], index[2 * i + 1]
        if t == 0:
            break
        data = bytearray()
        while True:
            sec = sectors[(t, s)]
            if sec[0] == 0:
                data += sec[2:sec[1] + 1]
                break
            data += sec[2:]
            t, s = sec[0], sec[1]
        pages.append(bytes(data))
    if pages and pages[0][:1] not in (bytes([ESC_RULER]), b'\0'):
        raise ConvError('not a geowrite document')
    return pages


def read_geowrite(data, opts):
    """a CVT file (or, with opts['sectors'], a real document's index)"""
    if 'sectors' in opts:
        pages = read_vlir(data, opts['sectors'])
    else:
        pages = read_cvt(data)
    e = Emitter()
    pt = PageText(e)
    for p in pages:
        pt.page(p)
    return bytes(e.out)


# ---------------------------------------------------------------- screen dumps
# A screen's memory saved to a file: the screen codes, row after row, then
# (if it was saved too) the colour memory, one byte for each character.
# Three screens: the C64's (40 x 25, $0400), the VIC-20's (22 x 23,
# $1e00) and an 80-column one (80 x 25): the PET's (at $8000, no colour)
# or the C128's VDC (its attribute memory: RGBI colours, bit 6 reverse,
# bit 7 the other character set). A dump is read whatever its load
# address: a file 2 bytes longer than one of the sizes below has one. The
# rest is the screen, and colour memory if there is room for it, after
# the screen's own bytes (1000) or a whole 1K (1024) of them.
# Reading: rows lose their blanks at the end and blank rows at the bottom
# go; reversed characters are RVS ON ... RVS OFF; a colour that changes
# (on a character that is not a blank) is the colour's PETSCII code.
# Writing: the text is printed on a screen as the C64's screen editor
# would print it: RETURN goes to the next row (unless the row before has
# just filled up), RVS and colour codes, the cursor keys, HOME and CLR
# work. The file is a PRG file with the screen's address; colour memory
# follows the screen codes when it is asked for. Text that runs past the
# bottom of the screen is too long.
class Screen:
    def __init__(self, cols, rows, region, address, default, mask):
        self.cols, self.rows, self.region, self.address = cols, rows, region, address
        self.cells = cols * rows
        self.default = default          # the colour of text that has none (VIC-II number)
        self.mask = mask                # the bits of colour memory that are the colour
        n, r = self.cells, region
        self.sizes = (n, r, n + n, r + n, r + r)


SCREENS = {'c64': Screen(40, 25, 1024, 0x0400, 14, 15),     # light blue
           'vic20': Screen(22, 23, 512, 0x1e00, 6, 7),      # blue
           '80': Screen(80, 25, 2048, 0x8000, 1, 15)}       # white
SCREEN_KINDS = ('c64', 'vic20', '80')
# the PETSCII codes of the 16 colours, in the VIC-II's order
PET_COLOURS = bytes([0x90, 0x05, 0x1c, 0x9f, 0x9c, 0x1e, 0x1f, 0x9e,
                     0x81, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0x9b])
# the C128 KERNAL's table at $ce5c: VIC-II colour -> VDC (RGBI) colour
VIC_TO_VDC = bytes([0, 15, 8, 7, 11, 4, 2, 13, 10, 12, 9, 6, 1, 5, 3, 14])
VDC_TO_VIC = bytes(VIC_TO_VDC.index(v) for v in range(16))
# the VIC-20 has the first 8 for text: the nearest of them for the others
VIC20_NEAREST = bytes([0, 1, 2, 3, 4, 5, 6, 7, 2, 2, 2, 0, 0, 5, 6, 1])
VDC_REVERSE, VDC_ALTERNATE = 0x40, 0x80
SCREEN_BLANK = 0x20
CRSR_DOWN, CRSR_UP, CRSR_RIGHT, CRSR_LEFT = 0x11, 0x91, 0x1d, 0x9d
HOME, CLR, SHIFT_RETURN = 0x13, 0x93, 0x8d


def screen_attr(kind, colour):
    """the colour memory's byte for a colour (VIC-II number)"""
    if kind == 'c64':
        return colour
    if kind == 'vic20':
        return VIC20_NEAREST[colour]
    return VIC_TO_VDC[colour] | VDC_ALTERNATE   # small letters, as vi64 shows text


def screen_colour(kind, attr):
    """the colour (VIC-II number) of a colour memory byte"""
    if kind == '80':
        return VDC_TO_VIC[attr & 15]
    return attr & SCREENS[kind].mask


def read_screen(data, opts):
    kind = opts.get('screen', 'c64')
    m = SCREENS[kind]
    if len(data) - 2 in m.sizes:
        data = data[2:]                 # a load address
    body = len(data)
    if body >= m.region + m.cells:
        colour = data[m.region:m.region + m.cells]
    elif body >= m.cells * 2:
        colour = data[m.cells:m.cells * 2]
    else:
        colour = None
    cells = bytes(data[:m.cells]) + bytes([SCREEN_BLANK]) * max(0, m.cells - body)
    e = Emitter()
    current, rvs, pending = m.default, False, 0

    def code(i):
        c = cells[i]
        if kind == '80' and colour is not None and colour[i] & VDC_REVERSE:
            c ^= 0x80
        return c

    for row in range(m.rows):
        base = row * m.cols
        end = m.cols
        while end and code(base + end - 1) == SCREEN_BLANK:
            end -= 1
        if not end:
            pending += 1                # blank rows: only if text follows
            continue
        for _ in range(pending):
            e.emit(CR)
        pending = 0
        for i in range(base, base + end):
            c = code(i)
            if colour is not None and c != SCREEN_BLANK:
                col = screen_colour(kind, colour[i])
                if col != current:
                    e.emit(PET_COLOURS[col])
                    current = col
            if bool(c & 0x80) != rvs:
                rvs = not rvs
                e.emit(RVS_ON if rvs else RVS_OFF)
            e.emit(screen_to_pet(c & 0x7f))
        if rvs:
            e.emit(RVS_OFF)
            rvs = False
        e.emit(CR)
    return bytes(e.out)


def write_screen(pet, opts):
    kind = opts.get('screen', 'c64')
    m = SCREENS[kind]
    cols, rows = m.cols, m.rows
    default = screen_attr(kind, m.default)
    cells = bytearray([SCREEN_BLANK]) * m.cells
    attrs = bytearray([default]) * m.cells
    row = col = 0
    rvs = wrapped = False
    attr = default
    for p in pet:
        if p in (CR, SHIFT_RETURN):
            if not wrapped:
                row, col = min(row + 1, rows), 0
            rvs = wrapped = False
        elif p == RVS_ON:
            rvs = True
        elif p == RVS_OFF:
            rvs = False
        elif p in PET_COLOURS:
            attr = screen_attr(kind, PET_COLOURS.index(p))
        elif p == CRSR_DOWN:
            row, wrapped = min(row + 1, rows), False
        elif p == CRSR_UP:
            row, wrapped = max(row - 1, 0), False
        elif p == CRSR_RIGHT:
            col, wrapped = col + 1, False
            if col == cols:
                row, col = min(row + 1, rows), 0
        elif p == CRSR_LEFT:
            wrapped = False
            if col:
                col -= 1
            elif row:
                row, col = row - 1, cols - 1
        elif p in (HOME, CLR):
            row = col = 0
            wrapped = False
            if p == CLR:
                cells[:] = bytes([SCREEN_BLANK]) * m.cells
                attrs[:] = bytes([default]) * m.cells
        else:
            n = norm_pet(p)
            if n < 0x20 or 0x80 <= n < 0xa0:
                continue                # another control code: no effect
            if row >= rows:
                raise ConvError('too long for one screen')
            i = row * cols + col
            cells[i] = pet_to_screen(n) | (0x80 if rvs else 0)
            attrs[i] = attr
            col += 1
            wrapped = False
            if col == cols:
                row, col, wrapped = row + 1, 0, True
    out = bytearray([m.address & 0xff, m.address >> 8]) + cells
    if opts.get('colours'):
        out += attrs
    return bytes(out)


# ---------------------------------------------------------------- Sinclair: ZX81, ZX80, Spectrum
# The 2x2 block graphics, as a pattern of the four quarters that are set:
# the Spectrum's own codes ($80 + pattern) use these bits.
Q_UR, Q_UL, Q_LR, Q_LL = 1, 2, 4, 8
# PETSCII has seven of them (and a blank); the others are those reversed
PET_QUADRANTS = {0xbe: Q_UL, 0xbc: Q_UR, 0xbb: Q_LL, 0xac: Q_LR,
                 0xa1: Q_UL | Q_LL, 0xa2: Q_LL | Q_LR, 0xbf: Q_UL | Q_LR}


def _pattern_pet(p):
    """pattern -> (PETSCII character, reversed)"""
    if p in (0, 15):
        return 0x20, p == 15
    for c, q in PET_QUADRANTS.items():
        if q == p:
            return c, False
        if q == 15 - p:
            return c, True
    raise AssertionError(p)


PATTERN_PET = [_pattern_pet(p) for p in range(16)]
PET_CHECKER, PET_CHECKER_LOW = 0xa6, 0xa8   # the grey of the ZX80 and ZX81: all, lower half
ZX_NEWLINE = 118
ZX81_NUMBER = 126                       # a number follows: 5 bytes (in BASIC lines)
ZX_INVERSE = 0x80
ZX_TEXT = '"\\$:?()><=+-*/;,.0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'
# code -> a pattern (0-15), or a PETSCII character (from $20 up; '\\' is the pound sign)
ZX81_CHARS = ([0x20, Q_UL, Q_UR, Q_UL | Q_UR, Q_LL, Q_UL | Q_LL, Q_LL | Q_UR, Q_UL | Q_UR | Q_LL,
               PET_CHECKER, PET_CHECKER_LOW, PET_CHECKER]
              + [ASCII_TO_PET[ord(c)] for c in '"\\$:?()><=+-*/;,.0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'])
ZX80_CHARS = ([0x20, ASCII_TO_PET[ord('"')], Q_UL | Q_LL, Q_LL | Q_LR, Q_UL, Q_UR, Q_LL, Q_LR,
               Q_LL | Q_UR, PET_CHECKER, PET_CHECKER_LOW, PET_CHECKER]
              + [ASCII_TO_PET[ord(c)] for c in '\\$:?()-+*/=><;,.0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'])
assert len(ZX81_CHARS) == len(ZX80_CHARS) == 64
TOKEN_LEAD, TOKEN_TRAIL = 1, 2          # a blank before it (unless one is there), after it
LT = TOKEN_LEAD | TOKEN_TRAIL


def _tokens(first, spec):
    """{code: (text, blanks)} from (text, blanks) pairs from code first on"""
    return {first + i: t for i, t in enumerate(spec)}


ZX81_TOKENS = _tokens(64, [('RND', 0), ('INKEY$', 0), ('PI', 0)])
ZX81_TOKENS.update(_tokens(192, [('"', 0), ('AT', TOKEN_TRAIL), ('TAB', TOKEN_TRAIL), ('?', 0)]
                           + [(w, TOKEN_TRAIL) for w in 'CODE VAL LEN SIN COS TAN ASN ACS ATN LN EXP INT '
                              'SQR SGN ABS PEEK USR STR$ CHR$ NOT'.split()]
                           + [('**', 0), ('OR', LT), ('AND', LT), ('<=', 0), ('>=', 0), ('<>', 0)]
                           + [(w, LT) for w in 'THEN TO STEP LPRINT LLIST STOP SLOW FAST NEW SCROLL '
                              'CONT DIM REM FOR GOTO GOSUB INPUT LOAD LIST LET PAUSE NEXT POKE PRINT '
                              'PLOT RUN SAVE RAND IF CLS UNPLOT CLEAR RETURN COPY'.split()]))
ZX80_TOKENS = _tokens(212, [('"', 0), ('THEN', LT), ('TO', LT), (';', 0), (',', 0), (')', 0),
                            ('(', 0), ('NOT', TOKEN_TRAIL), ('-', 0), ('+', 0), ('*', 0), ('/', 0),
                            ('AND', LT), ('OR', LT), ('**', 0), ('=', 0), ('>', 0), ('<', 0)]
                      + [(w, LT) if w != '?' else ('?', 0) for w in
                         'LIST RETURN CLS DIM SAVE FOR GO_TO POKE INPUT RANDOMISE LET ? ? NEXT PRINT ? '
                         'NEW RUN STOP CONTINUE IF GO_SUB LOAD CLEAR REM ?'.replace('_', '~').split()])
ZX80_TOKENS = {k: (t.replace('~', ' '), b) for k, (t, b) in ZX80_TOKENS.items()}
SPECTRUM_FIRST_TOKEN = 0xa5
SPECTRUM_TOKENS = _tokens(SPECTRUM_FIRST_TOKEN, [('RND', 0), ('INKEY$', 0), ('PI', 0)]
                          + [(w.replace('~', ' '), TOKEN_TRAIL) for w in
                             'FN POINT SCREEN$ ATTR AT TAB VAL$ CODE VAL LEN SIN COS TAN ASN ACS ATN LN '
                             'EXP INT SQR SGN ABS PEEK IN USR STR$ CHR$ NOT BIN'.split()]
                          + [('OR', LT), ('AND', LT), ('<=', 0), ('>=', 0), ('<>', 0)]
                          + [(w.replace('~', ' '), TOKEN_LEAD if w.endswith('#') else LT) for w in
                             'LINE THEN TO STEP DEF~FN CAT FORMAT MOVE ERASE OPEN~# CLOSE~# MERGE '
                             'VERIFY BEEP CIRCLE INK PAPER FLASH BRIGHT INVERSE OVER OUT LPRINT LLIST '
                             'STOP READ DATA RESTORE NEW BORDER CONTINUE DIM REM FOR GO~TO GO~SUB INPUT '
                             'LOAD LIST LET PAUSE NEXT POKE PRINT PLOT RUN SAVE RANDOMIZE IF CLS DRAW '
                             'CLEAR RETURN COPY'.split()])
assert len(ZX81_TOKENS) == 67 and len(ZX80_TOKENS) == 44 and len(SPECTRUM_TOKENS) == 91
assert max(ZX81_TOKENS) == max(ZX80_TOKENS) == max(SPECTRUM_TOKENS) == 255


class SinclairOut:
    """PETSCII from Sinclair characters: reverse as RVS ON/OFF, keywords
    with the blanks a listing shows around them"""
    def __init__(self):
        self.e = Emitter()
        self.rvs = False
        self.last = CR

    def put(self, p, rvs=False):
        if rvs != self.rvs:
            self.rvs = rvs
            self.e.emit(RVS_ON if rvs else RVS_OFF)
        self.e.emit(p)
        self.last = p

    def pattern(self, p, rvs=False):
        c, r = PATTERN_PET[p]
        self.put(c, rvs != r)

    def token(self, t, rvs=False):
        text, blanks = t
        if blanks & TOKEN_LEAD and self.last not in (0x20, CR):
            self.put(0x20, rvs)
        for ch in text:
            self.put(ASCII_TO_PET[ord(ch)], rvs)
        if blanks & TOKEN_TRAIL:
            self.put(0x20, rvs)

    def rvs_off(self):
        if self.rvs:
            self.rvs = False
            self.e.emit(RVS_OFF)

    def newline(self):
        self.rvs_off()
        self.e.emit(CR)
        self.last = CR

    def colour(self, p):
        self.e.emit(p)


def read_zx81(data, opts):
    zx80 = opts.get('zx', 'zx81') == 'zx80'
    chars, tokens = (ZX80_CHARS, ZX80_TOKENS) if zx80 else (ZX81_CHARS, ZX81_TOKENS)
    o = SinclairOut()
    skip = 0
    for b in data:
        if skip:
            skip -= 1
        elif b == ZX_NEWLINE:
            o.newline()
        elif b == ZX81_NUMBER and not zx80:
            skip = 5
        elif not b & 0x40:
            v = chars[b & 0x3f]
            if v < 0x10:
                o.pattern(v, bool(b & ZX_INVERSE))
            else:
                o.put(v, bool(b & ZX_INVERSE))
        elif b in tokens:
            o.token(tokens[b])
    o.rvs_off()
    return bytes(o.e.out)


def _zx_encoder(chars):
    """ASCII ($20-$7f) -> ZX code; and pattern -> ZX code (with inverse)"""
    enc = [chars.index(ASCII_TO_PET[ord('?')])] * 96
    for code, v in enumerate(chars):
        if v >= 0x20 and v not in (PET_CHECKER, PET_CHECKER_LOW):
            a = PET_TO_ASCII[v]
            enc[a - 0x20] = code
            if 0x41 <= a <= 0x5a:
                enc[(a | 0x20) - 0x20] = code   # small letters too
    pat = [None] * 16
    for code, v in enumerate(chars):
        if v < 0x10 or v == 0x20:
            p = 0 if v == 0x20 else v
            pat[p] = code
            pat[15 - p] = code | ZX_INVERSE if pat[15 - p] is None else pat[15 - p]
    return bytes(enc), bytes(pat)


ZX81_ENCODER = _zx_encoder(ZX81_CHARS)
ZX80_ENCODER = _zx_encoder(ZX80_CHARS)


def write_zx81(pet, opts):
    zx80 = opts.get('zx', 'zx81') == 'zx80'
    chars = ZX80_CHARS if zx80 else ZX81_CHARS
    enc, pat = ZX80_ENCODER if zx80 else ZX81_ENCODER
    out = bytearray()
    rvs = False
    for p in pet:
        if p == CR:
            out.append(ZX_NEWLINE)
            rvs = False
        elif p == RVS_ON:
            rvs = True
        elif p == RVS_OFF:
            rvs = False
        else:
            n = norm_pet(p)
            if n == 0xa0:
                n = 0x20
            inv = ZX_INVERSE if rvs else 0
            if n == 0x20 or n in PET_QUADRANTS:
                q = PET_QUADRANTS.get(n, 0)
                out.append(pat[15 - q if rvs else q])
            elif n in (PET_CHECKER, PET_CHECKER_LOW):
                out.append(chars.index(n) | inv)
            elif PET_TO_ASCII[n]:
                out.append(enc[PET_TO_ASCII[n] - 0x20] | inv)
    return bytes(out)


# The Spectrum: ASCII, but $5e is the up arrow, $60 the pound sign and
# $7f the copyright sign; $80-$8f the block graphics, $90-$a4 the user's
# graphics ("?"), $a5-$ff the keywords. Its control codes: INK, PAPER,
# FLASH, BRIGHT, INVERSE, OVER (each with a number after it), AT and TAB
# (two), and 14 before a number's 5 bytes. INK is a colour code (PAPER and
# the others are dropped), INVERSE is reverse; both are written so too.
# A Tasword Two file is text in lines of 64 characters, without RETURNs,
# at most 320 of them; lines are cut at a blank when the text is written.
SP_INK, SP_PAPER, SP_FLASH, SP_BRIGHT, SP_INVERSE, SP_OVER, SP_AT, SP_TAB = range(0x10, 0x18)
SP_NUMBER = 0x0e
SP_POUND, SP_COPYRIGHT = 0x60, 0x7f
SP_GRAPHICS, SP_UDG = 0x80, 0x90
# the Spectrum's 8 colours as PETSCII codes, and each PETSCII colour's ink
SPECTRUM_PET_COLOURS = bytes(PET_COLOURS[c] for c in (0, 6, 2, 4, 5, 3, 7, 1))
PET_COLOUR_INK = bytes([0, 7, 2, 5, 3, 4, 1, 6, 2, 2, 2, 0, 0, 4, 1, 7])
TASWORD_WIDTH, TASWORD_LINES = 64, 320


def spectrum_char(o, b, rvs):
    """one character of Spectrum text (not a control code)"""
    if b < 0x80:
        if b == SP_POUND:
            o.put(0x5c, rvs)
        elif b == SP_COPYRIGHT:
            o.put(QUESTION, rvs)
        else:
            o.put(ASCII_TO_PET[b], rvs)
    elif b < SP_UDG:
        o.pattern(b & 15, rvs)
    elif b < SPECTRUM_FIRST_TOKEN:
        o.put(QUESTION, rvs)
    else:
        o.token(SPECTRUM_TOKENS[b], rvs)


def read_spectrum(data, opts):
    o = SinclairOut()
    if opts.get('zx') == 'tasword':
        pending = 0
        for i in range(0, len(data), TASWORD_WIDTH):
            line = data[i:i + TASWORD_WIDTH].rstrip(b' ')
            if not line:
                pending += 1
                continue
            for _ in range(pending):
                o.newline()
            pending = 0
            for b in line:
                if b >= 0x20:
                    spectrum_char(o, b, False)
            o.newline()
        return bytes(o.e.out)
    inverse = last_cr = False
    i = 0
    while i < len(data):
        b = data[i]
        i += 1
        cr, last_cr = last_cr, False
        if b == CR:
            o.newline()
            inverse, last_cr = False, True
        elif b == LF:
            if not cr:
                o.newline()
                inverse = False
        elif SP_INK <= b <= SP_OVER:
            if i < len(data):
                n = data[i]
                if b == SP_INK and n < 8:
                    o.colour(SPECTRUM_PET_COLOURS[n])
                elif b == SP_INVERSE:
                    inverse = n != 0
            i += 1
        elif b in (SP_AT, SP_TAB):
            i += 2
        elif b == SP_NUMBER:
            i += 5
        elif b == TAB:
            o.e.tab()
        elif b >= 0x20:
            spectrum_char(o, b, inverse)
    o.rvs_off()
    return bytes(o.e.out)


def spectrum_byte(p):
    """a PETSCII character (not a control code) as a Spectrum byte, or None"""
    n = norm_pet(p)
    if n in PET_QUADRANTS:
        return SP_GRAPHICS | PET_QUADRANTS[n]
    a = PET_TO_ASCII[n]
    if not a:
        return None
    if a == 0x5c:
        return SP_POUND                 # the pound sign
    if a == 0x60:
        return QUESTION                 # the Spectrum has no grave accent
    return a


def write_spectrum(pet, opts):
    if opts.get('zx') == 'tasword':
        lines, cur = [], bytearray()

        def end_line(text):
            if len(lines) == TASWORD_LINES:
                raise ConvError('too long for tasword')
            lines.append(bytes(text) + b' ' * (TASWORD_WIDTH - len(text)))
        for p in pet:
            if p == CR:
                end_line(cur)
                cur = bytearray()
                continue
            b = spectrum_byte(p)
            if b is None:
                continue
            if len(cur) == TASWORD_WIDTH:
                if b == 0x20:
                    end_line(cur)       # the blank is where the line breaks
                    cur = bytearray()
                    continue
                k = cur.rfind(b' ')
                if k > 0:
                    end_line(cur[:k])
                    cur = cur[k + 1:]
                else:
                    end_line(cur)
                    cur = bytearray()
            cur.append(b)
        if cur:
            end_line(cur)
        return b''.join(lines)
    out = bytearray()
    inverse = False
    for p in pet:
        if p == CR:
            if inverse:
                out += bytes([SP_INVERSE, 0])
                inverse = False
            out.append(CR)
        elif p in (RVS_ON, RVS_OFF):
            if inverse != (p == RVS_ON):
                inverse = p == RVS_ON
                out += bytes([SP_INVERSE, int(inverse)])
        elif p in PET_COLOURS:
            out += bytes([SP_INK, PET_COLOUR_INK[PET_COLOURS.index(p)]])
        else:
            b = spectrum_byte(p)
            if b is not None:
                out.append(b)
    return bytes(out)


def read_zx(data, opts):
    """z: ZX81, ZX80, Spectrum text or Tasword"""
    if opts.get('zx', 'zx81') in ('zx81', 'zx80'):
        return read_zx81(data, opts)
    return read_spectrum(data, opts)


def write_zx(pet, opts):
    if opts.get('zx', 'zx81') in ('zx81', 'zx80'):
        return write_zx81(pet, opts)
    return write_spectrum(pet, opts)


# ---------------------------------------------------------------- Amiga IFF FTXT
# "FORM", its length, "FTXT", then chunks: an ID, a length (big-endian,
# 32 bits), the data, a pad byte when the length is odd. The text is in
# the CHRS chunks, one stream: 8-bit ISO/ANSI text (Latin-1), LF ending a
# line (CR is not a line end); ESC, CSI and string sequences are skipped
# (a "stripping" reader), SS2/SS3 and their character give "?". Other
# chunks (FONS, nested FORMs) are skipped. Written: one CHRS chunk; the
# lengths come first, so CONV takes two passes, the first to measure.
FTXT_TEXT, FTXT_ESC, FTXT_CSI, FTXT_STRING, FTXT_SS = range(5)
ESC, CSI, ST = 0x1b, 0x9b, 0x9c
FTXT_STRINGS = (0x90, 0x9d, 0x9e, 0x9f)         # DCS, OSC, PM, APC: up to ST
FTXT_SINGLE_SHIFTS = (0x8e, 0x8f)               # SS2, SS3
LENGTH_MAX = 0xffffff                           # (CONV counts 24 bits)


def be32(b):
    return int.from_bytes(bytes(b), 'big')


def read_ftxt(data, opts):
    if data[:4] != b'FORM' or data[8:12] != b'FTXT':
        raise ConvError('not an iff ftxt file')
    text = bytearray()
    pos = 12
    while pos + 8 <= len(data):
        cid, n = data[pos:pos + 4], data[pos + 4:pos + 8]
        n = LENGTH_MAX if n[0] else be32(n)
        pos += 8
        if cid == b'CHRS':
            text += data[pos:pos + n]
        pos += n + (n & 1)
    e = Emitter()
    state = FTXT_TEXT
    for b in text:
        if state == FTXT_ESC:
            if not 0x20 <= b <= 0x2f:
                state = FTXT_TEXT               # the final byte
        elif state == FTXT_CSI:
            if not 0x20 <= b <= 0x3f:
                state = FTXT_TEXT
        elif state == FTXT_STRING:
            if b == ST:
                state = FTXT_TEXT
        elif state == FTXT_SS:
            e.emit(QUESTION)                    # a character of another set
            state = FTXT_TEXT
        elif b == LF:
            e.emit(CR)
        elif b == ESC:
            state = FTXT_ESC
        elif b == CSI:
            state = FTXT_CSI
        elif b in FTXT_STRINGS:
            state = FTXT_STRING
        elif b in FTXT_SINGLE_SHIFTS:
            state = FTXT_SS
        elif b < 0x20 or 0x7f <= b < 0xa0:
            pass                                # other controls: not used
        elif b >= 0xa0:
            e.emit({LATIN1_POUND: ASCII_TO_PET[BACKSLASH], LATIN1_SPACE: 0x20}.get(b, QUESTION))
        elif ASCII_TO_PET[b]:
            e.emit(ASCII_TO_PET[b])
    return bytes(e.out)


def write_ftxt(pet, opts):
    text = bytearray()
    for p in pet:
        if p == CR:
            text.append(LF)
            continue
        a = PET_TO_ASCII[p]
        if a:
            text.append(LATIN1_POUND if a == BACKSLASH else a)
    n = len(text)
    pad = b'\0' if n & 1 else b''
    return (b'FORM' + (12 + n + len(pad)).to_bytes(4, 'big') + b'FTXT'
            + b'CHRS' + n.to_bytes(4, 'big') + bytes(text) + pad)


READERS = {'p': read_petscii, 'a': read_ascii, 'b': read_baudot, 'e': read_ebcdic,
           's': read_speedscript, 'g': read_geowrite, 'c': read_cpm, 't': read_atascii,
           'i': read_apple, 'd': read_screen, 'z': read_zx, 'f': read_ftxt}
WRITERS = {'p': write_petscii, 'a': write_ascii, 'b': write_baudot, 'e': write_ebcdic,
           's': write_speedscript, 'g': write_geowrite, 'c': write_cpm, 't': write_atascii,
           'i': write_apple, 'd': write_screen, 'z': write_zx, 'f': write_ftxt}


def convert(data, src, dst, opts_in=None, opts_out=None):
    """the file CONV makes from data (format letters as at its prompt)"""
    pet = READERS[src](bytes(data), opts_in or {})
    return WRITERS[dst](pet, opts_out or {})


def lines_of(pet):
    """the line count CONV shows: RETURNs, and a last line without one"""
    return pet.count(CR) + (1 if pet and pet[-1] != CR else 0)


# ---------------------------------------------------------------- the tables, as assembly
def asm_rows(label, data, comment, per_row=16, notes=None):
    out = [';' + ' ' + comment if comment else '', label]
    for i in range(0, len(data), per_row):
        row = data[i:i + per_row]
        line = '        !byte ' + ', '.join(str(x) for x in row)
        note = notes(i) if notes else '%d-%d' % (i, i + len(row) - 1)
        out.append(line.ljust(31) + ' ; ' + note)
    return out


LICENSE_LINES = ['; vi64 - a vi-style screen editor for the Commodore 64, with SLICE and SPLICE',
                 '; Copyright (C) 2026  PRD Labs',
                 '; SPDX-License-Identifier: GPL-3.0-or-later',
                 '; The PRD Labs name and logo are trademarks, not licensed under the GPL',
                 '; (an additional term under its section 7(e)): see TRADEMARKS.md.',
                 ';']


def tables_head(what):
    return LICENSE_LINES + ['; %s, made by tools/convref.py --asm (do not edit:' % what,
                            '; change convref.py and run it again; build.sh checks they agree).',
                            '; Numbers are decimal; a 0 means the character is dropped.', '']


def tables_asm():
    """{path under src/tools: text}: the core's tables and the modules'"""
    files = {}
    lines = tables_head("CONV's character tables (the core's)")
    lines += asm_rows('pet_to_ascii', PET_TO_ASCII,
                      'PETSCII -> ASCII, for each PETSCII code (RETURN is handled first)')
    lines += [''] + asm_rows('ascii_to_pet', ASCII_TO_PET,
                             'ASCII -> PETSCII, for ASCII 0-127 (TAB, LF, RETURN are handled first)')
    files['conv_tables.asm'] = lines

    lines = tables_head("The Baudot modules' tables") + [';@@ reader']
    letters = bytes(ord(LETTERS[c]) if c in LETTERS else 0 for c in range(32))
    lines += asm_rows('baudot_letters', letters, 'Baudot code -> ASCII, letters shift')
    for v, name in (('ita2', 'ITA2'), ('ustty', 'US TTY')):
        figs = bytes(ord(FIGURES[v][c]) if c in FIGURES[v] else 0 for c in range(32))
        lines += [''] + asm_rows('baudot_figures_' + v, figs,
                                 'Baudot code -> ASCII, figures shift, ' + name)
    lines += ['', ';@@ writer']
    for v, name in (('ita2', 'ITA2'), ('ustty', 'US TTY')):
        lines += asm_rows('ascii_to_baudot_' + v, bytes(baudot_encoder(v)),
                          'ASCII -> Baudot code + 64 (letters) or + 128 (figures), ' + name) + ['']
    files['conv/baudot_tables.asm'] = lines

    lines = tables_head("The EBCDIC modules' tables") + [';@@ reader']
    lines += asm_rows('ebcdic_to_ascii', EBCDIC_TO_ASCII, 'EBCDIC (code page 037) -> ASCII; NL gives LF')
    lines += ['', ';@@ writer'] + asm_rows('ascii_to_ebcdic', ASCII_TO_EBCDIC, 'ASCII -> EBCDIC (code page 037)')
    files['conv/ebcdic_tables.asm'] = lines

    lines = tables_head("The ATASCII modules' tables") + [';@@ reader']
    lines += asm_rows('atascii_to_ascii', ATASCII_TO_ASCII,
                      'ATASCII (bit 7 cleared) -> ASCII; $7f gives TAB, a graphic "?"')
    lines += ['', ';@@ writer'] + asm_rows('ascii_to_atascii', ASCII_TO_ATASCII, 'ASCII -> ATASCII')
    files['conv/atascii_tables.asm'] = lines

    lines = tables_head("The geoWrite writer's tables") + [';@@ reader', ';@@ writer']
    lines += asm_rows('geo_page_header', PAGE_HEADER,
                      'the start of every page: ruler (regular page, no tabs) and font (BSW 9)')
    lines += [''] + asm_rows('geo_info_block', info_block(),
                             'the INFO block: icon, class "Write Image V2.0", parent geoWrite,'
                             ' page settings', notes=lambda i: 'bytes %d-%d of the sector' % (i + 2, min(i + 17, 255)))
    files['conv/geowrite_tables.asm'] = lines

    kinds = [SCREENS[k] for k in SCREEN_KINDS]
    names = lambda i: '%s' % ', '.join(SCREEN_KINDS)
    lines = tables_head("The screen dump modules' tables") + [';@@ reader']
    lines += screen_common(kinds)
    lines += [''] + asm_rows('screen_masks', bytes(m.mask for m in kinds),
                             'the bits of colour memory that are the colour (the VDC: a table)', notes=names)
    sizes = [s for m in kinds for s in m.sizes]
    lines += [''] + asm_rows('screen_sizes_low', bytes(s & 0xff for s in sizes),
                             'the sizes a dump has: the screen, its whole 1K (512, 2K), and colour'
                             ' memory after each', per_row=5, notes=lambda i: SCREEN_KINDS[i // 5])
    lines += [''] + asm_rows('screen_sizes_high', bytes(s >> 8 for s in sizes), 'and the high bytes', per_row=5,
                             notes=lambda i: SCREEN_KINDS[i // 5])
    lines += [''] + asm_rows('screen_defaults', bytes(m.default for m in kinds),
                             'the colour of text that has none (VIC-II colours)', notes=names)
    lines += [''] + asm_rows('pet_colours', PET_COLOURS, 'the PETSCII codes of the 16 VIC-II colours')
    lines += [''] + asm_rows('vdc_to_vic', VDC_TO_VIC, "the VDC's RGBI colours as VIC-II colours")
    lines += ['', ';@@ writer'] + screen_common(kinds)
    lines += [''] + asm_rows('screen_cells_low', bytes(m.cells & 0xff for m in kinds),
                             'characters on the screen', notes=names)
    lines += [''] + asm_rows('screen_cells_high', bytes(m.cells >> 8 for m in kinds), 'and the high bytes',
                             notes=names)
    lines += [''] + asm_rows('screen_address_high', bytes(m.address >> 8 for m in kinds),
                             "the screen's address (the load address), high byte", notes=names)
    lines += [''] + asm_rows('screen_default_attrs', bytes(screen_attr(k, SCREENS[k].default)
                                                           for k in SCREEN_KINDS),
                             'the colour memory of text that has no colour', notes=names)
    lines += [''] + asm_rows('screen_attrs', bytes(screen_attr(k, c) for k in SCREEN_KINDS for c in range(16)),
                             "colour memory for each VIC-II colour: the C64's, the VIC-20's, the VDC's",
                             notes=lambda i: SCREEN_KINDS[i // 16])
    lines += [''] + asm_rows('pet_colours', PET_COLOURS, 'the PETSCII codes of the 16 VIC-II colours')
    files['conv/screen_tables.asm'] = lines

    lines = tables_head("The ZX81 and ZX80 modules' tables") + [';@@ reader']
    for name, chars in (('zx81', ZX81_CHARS), ('zx80', ZX80_CHARS)):
        lines += asm_rows(name + '_chars', bytes(chars),
                          name.upper() + ' character -> a block graphic (1-15) or PETSCII') + ['']
    lines += pattern_tables()
    lines += [''] + token_rows('zx81_tokens', ZX81_TOKENS, 'the ZX81') + ['']
    lines += token_rows('zx80_tokens', ZX80_TOKENS, 'the ZX80')
    lines += ['', ';@@ writer']
    for name, (enc, pat) in (('zx81', ZX81_ENCODER), ('zx80', ZX80_ENCODER)):
        lines += asm_rows('ascii_to_' + name, enc, 'ASCII ($20-$7f) -> %s character ("?" if it has none)'
                          % name.upper(), notes=lambda i: '%d-%d' % (i + 32, i + 47)) + ['']
        lines += asm_rows('pattern_' + name, pat, 'block graphic -> %s character' % name.upper()) + ['']
    lines += quadrant_tables(True)
    greys = bytes(ch.index(g) for ch in (ZX81_CHARS, ZX80_CHARS) for g in (PET_CHECKER, PET_CHECKER_LOW))
    lines += [''] + asm_rows('zx_greys', greys, 'the grey characters, all and lower half: the ZX81\'s, the ZX80\'s')
    files['conv/zx81_tables.asm'] = lines

    lines = tables_head("The Spectrum modules' tables") + [';@@ reader']
    lines += token_rows('spectrum_tokens', SPECTRUM_TOKENS, 'the Spectrum') + ['']
    lines += pattern_tables()
    lines += [''] + asm_rows('spectrum_pet_colours', SPECTRUM_PET_COLOURS,
                             "the Spectrum's 8 colours (INK) as PETSCII colour codes")
    lines += ['', ';@@ writer'] + quadrant_tables(False)
    lines += [''] + asm_rows('pet_colours', PET_COLOURS, 'the PETSCII codes of the 16 VIC-II colours')
    lines += [''] + asm_rows('pet_colour_ink', PET_COLOUR_INK, "each of them as the Spectrum's INK colour")
    files['conv/spectrum_tables.asm'] = lines
    return {k: '\n'.join(v).rstrip('\n') + '\n' for k, v in files.items()}


def screen_common(kinds):
    names = lambda i: ', '.join(SCREEN_KINDS)
    lines = asm_rows('screen_cols', bytes(m.cols for m in kinds),
                     'the screens: the C64, the VIC-20, 80 columns (PET, C128)', notes=names)
    lines += [''] + asm_rows('screen_rows', bytes(m.rows for m in kinds), 'and their rows', notes=names)
    return lines


def pattern_tables():
    lines = asm_rows('pattern_pet', bytes(c for c, r in PATTERN_PET),
                     'block graphic (1 upper right, 2 upper left, 4 lower right, 8 lower left)'
                     ' -> PETSCII')
    lines += [''] + asm_rows('pattern_rvs', bytes(int(r) for c, r in PATTERN_PET), 'and 1 if it is reversed')
    return lines


def quadrant_tables(with_blank):
    items = ([(0x20, 0)] if with_blank else []) + list(PET_QUADRANTS.items())
    lines = asm_rows('quadrant_chars', bytes(c for c, q in items),
                     "PETSCII's block graphics" + (' (and the blank)' if with_blank else ''))
    lines += [''] + asm_rows('quadrant_patterns', bytes(q for c, q in items), 'and their quarters')
    return lines


def token_rows(label, tokens, machine):
    """the keywords, in order: their blanks (1 before, 2 after), then the
    letters in ASCII, the last with bit 7 set"""
    out = ['; the keywords of %s: blanks (1 before, 2 after), then the text in ASCII,' % machine,
           '; its last character with bit 7 set', label]
    for code in sorted(tokens):
        text, blanks = tokens[code]
        b = [blanks] + [ord(ch) for ch in text]
        b[-1] |= 0x80
        out.append(('        !byte ' + ', '.join(str(x) for x in b)).ljust(31) + ' ; %d %s' % (code, text))
    return out


if __name__ == '__main__':
    import os
    if sys.argv[1:2] in (['--asm'], ['--check']) and len(sys.argv) == 3:
        root = sys.argv[2]
        bad = []
        for path, text in tables_asm().items():
            full = os.path.join(root, path)
            if sys.argv[1] == '--asm':
                open(full, 'w').write(text)
            elif not os.path.exists(full) or open(full, encoding='latin-1').read() != text:
                bad.append(full)
        if bad:
            print('out of date: %s (python3 tools/convref.py --asm %s)' % (', '.join(bad), root))
            sys.exit(1)
    else:
        print(__doc__)
        sys.exit(2)
