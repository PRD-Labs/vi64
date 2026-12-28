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

"""mksplash - make a SPLASH file, the picture the tools show as they start.

usage: mksplash.py picture.png splash.prg [--preview preview.png]

The picture is a 320x200 PNG in the C64's colours. Its most common colour
is the background (and the border); every 8x8 cell may hold one other
colour. Each different cell (its pixels and its colour) becomes a
character of a character set of its own, so the picture may have at most
255 different cells besides the blank one.

The SPLASH file is data only, no code. It is a PRG file whose load address
($8000) the tools do not use: they load it there themselves (SPLASH_LOAD
in src/tools/t_head.asm). After the load address come:

    0    "SPL" and 1, the format's version
    4    the border's colour, 5 the background's (0-15)
    6    N, the number of characters (1-255); character 0 is blank
    7    the picture's column, 8 its row, on the 40x25 screen
    9    its width, 10 its height, in characters
    11   N*8 bytes: the characters, 8 bytes each, top row first
         N bytes: each character's colour
         width*height bytes: the picture's characters, row by row

The rest of the screen shows character 0. --preview writes what the C64
will show, three times as big, as a PNG.

No modules beyond Python's own: the PNG reader and writer are below.
"""
import struct
import sys
import zlib

LOAD_ADDRESS = 0x8000
MAGIC = b'SPL\x01'
HEADER_LEN = 11
COLUMNS, ROWS = 40, 25
WIDTH, HEIGHT = COLUMNS * 8, ROWS * 8
MAX_CHARS = 255

# the C64's 16 colours (Pepto's measurements)
PALETTE = [(0x00, 0x00, 0x00), (0xff, 0xff, 0xff), (0x68, 0x37, 0x2b), (0x70, 0xa4, 0xb2),
           (0x6f, 0x3d, 0x86), (0x58, 0x8d, 0x43), (0x35, 0x28, 0x79), (0xb8, 0xc7, 0x6f),
           (0x6f, 0x4f, 0x25), (0x43, 0x39, 0x00), (0x9a, 0x67, 0x59), (0x44, 0x44, 0x44),
           (0x6c, 0x6c, 0x6c), (0x9a, 0xd2, 0x84), (0x6c, 0x5e, 0xb5), (0x95, 0x95, 0x95)]


class SplashError(Exception):
    pass


# ---------------------------------------------------------------- PNG

def read_png(path):
    """-> (width, height, rows of (r, g, b) tuples) for an 8-bit PNG that
    is not interlaced (grey, RGB, palette, grey+alpha or RGBA)"""
    data = open(path, 'rb').read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise SplashError('%s: not a PNG file' % path)
    pos, idat, plte = 8, b'', None
    while pos < len(data):
        length, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b'IHDR':
            w, h, depth, ctype, _, _, interlace = struct.unpack('>IIBBBBB', body)
        elif kind == b'PLTE':
            plte = [tuple(body[i:i + 3]) for i in range(0, len(body), 3)]
        elif kind == b'IDAT':
            idat += body
        elif kind == b'IEND':
            break
    if depth != 8 or interlace:
        raise SplashError('%s: only 8-bit PNGs without interlacing' % path)
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(idat)
    stride = w * channels
    rows, prev, pos = [], bytearray(stride), 0
    for _ in range(h):
        filt, line = raw[pos], bytearray(raw[pos + 1:pos + 1 + stride])
        pos += 1 + stride
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b = prev[i]
            c = prev[i - channels] if i >= channels else 0
            if filt == 1:
                line[i] = (line[i] + a) & 255
            elif filt == 2:
                line[i] = (line[i] + b) & 255
            elif filt == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif filt == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        px = []
        for x in range(w):
            v = line[x * channels:(x + 1) * channels]
            if ctype == 3:
                px.append(plte[v[0]])
            elif ctype in (0, 4):
                px.append((v[0], v[0], v[0]))
            else:
                px.append(tuple(v[:3]))
        rows.append(px)
    return w, h, rows


def write_png(path, rows):
    """rows of (r, g, b) tuples -> an RGB PNG"""
    h, w = len(rows), len(rows[0])
    raw = b''.join(b'\0' + bytes(c for px in row for c in px) for row in rows)

    def chunk(kind, body):
        return (struct.pack('>I', len(body)) + kind + body
                + struct.pack('>I', zlib.crc32(kind + body) & 0xffffffff))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


# ---------------------------------------------------------------- the file

def nearest(rgb):
    """the C64 colour nearest to an (r, g, b) colour"""
    return min(range(16), key=lambda i: sum((a - b) ** 2 for a, b in zip(rgb, PALETTE[i])))


def encode(rows):
    """rows of (r, g, b) tuples, 320x200 -> the SPLASH file's bytes"""
    if len(rows) != HEIGHT or any(len(r) != WIDTH for r in rows):
        raise SplashError('the picture must be %dx%d' % (WIDTH, HEIGHT))
    seen = {}
    pixels = [[seen.setdefault(rgb, nearest(rgb)) for rgb in row] for row in rows]
    counts = [0] * 16
    for row in pixels:
        for c in row:
            counts[c] += 1
    background = counts.index(max(counts))
    chars = {(bytes(8), background): 0}       # (pattern, colour) -> character
    cells = [[0] * COLUMNS for _ in range(ROWS)]
    problems = []
    for cy in range(ROWS):
        for cx in range(COLUMNS):
            pattern, colours = bytearray(8), set()
            for y in range(8):
                for x in range(8):
                    c = pixels[cy * 8 + y][cx * 8 + x]
                    if c != background:
                        pattern[y] |= 0x80 >> x
                        colours.add(c)
            if len(colours) > 1:
                problems.append('cell %d,%d has %d colours' % (cx, cy, len(colours)))
                continue
            key = (bytes(pattern), colours.pop() if colours else background)
            if not any(pattern):
                key = (bytes(8), background)
            cells[cy][cx] = chars.setdefault(key, len(chars))
    if problems:
        raise SplashError('one colour besides the background per 8x8 cell: '
                          + '; '.join(problems[:8]) + (' ...' if len(problems) > 8 else ''))
    if len(chars) > MAX_CHARS:
        raise SplashError('%d different cells: at most %d' % (len(chars), MAX_CHARS))
    used = [(cx, cy) for cy in range(ROWS) for cx in range(COLUMNS) if cells[cy][cx]]
    if used:
        left = min(x for x, _ in used)
        top = min(y for _, y in used)
        width = max(x for x, _ in used) - left + 1
        height = max(y for _, y in used) - top + 1
    else:
        left, top, width, height = 0, 0, 1, 1
    table = sorted(chars, key=chars.get)
    out = bytearray(struct.pack('<H', LOAD_ADDRESS))
    out += MAGIC + bytes([background, background, len(table), left, top, width, height])
    for pattern, _ in table:
        out += pattern
    out += bytes(colour for _, colour in table)
    for cy in range(top, top + height):
        out += bytes(cells[cy][left:left + width])
    return bytes(out)


def decode(data):
    """a SPLASH file's bytes -> a dict of its parts (the PRG load address
    first); raises SplashError if the tools would not show it"""
    body = data[2:]
    if body[:4] != MAGIC or len(body) < HEADER_LEN:
        raise SplashError('not a SPLASH file')
    border, background, count, left, top, width, height = body[4:HEADER_LEN]
    if not count or not width or not height or left + width > COLUMNS or top + height > ROWS:
        raise SplashError('bad header')
    pos = HEADER_LEN
    patterns = [body[pos + i * 8:pos + i * 8 + 8] for i in range(count)]
    pos += count * 8
    colours = body[pos:pos + count]
    pos += count
    region = body[pos:pos + width * height]
    if pos + width * height != len(body):
        raise SplashError('the file is %d bytes long, not %d' % (len(body), pos + width * height))
    screen = bytearray(1024)
    colour_ram = {}
    for r in range(height):
        for c in range(width):
            ch = region[r * width + c]
            screen[(top + r) * COLUMNS + left + c] = ch
            colour_ram[(top + r) * COLUMNS + left + c] = colours[ch]
    return dict(border=border, background=background, chars=b''.join(patterns),
                colours=colours, left=left, top=top, width=width, height=height,
                screen=bytes(screen), colour_ram=colour_ram)


def render(data, scale=3):
    """what the C64 shows for a SPLASH file: rows of (r, g, b) tuples"""
    s = decode(data)
    rows = []
    for y in range(HEIGHT):
        row = []
        for x in range(WIDTH):
            cell = (y // 8) * COLUMNS + x // 8
            ch = s['screen'][cell]
            bits = s['chars'][ch * 8 + y % 8]
            on = bits & (0x80 >> (x % 8))
            row.append(PALETTE[s['colour_ram'].get(cell, s['background']) if on else s['background']])
        row = [px for px in row for _ in range(scale)]
        rows += [row] * scale
    return rows


def main(argv):
    if len(argv) not in (3, 5) or (len(argv) == 5 and argv[3] != '--preview'):
        print(__doc__.split('\n\n')[1])
        return 2
    try:
        _, _, rows = read_png(argv[1])
        data = encode(rows)
        decode(data)
    except SplashError as e:
        print('mksplash: %s: %s' % (argv[1], e))
        return 1
    open(argv[2], 'wb').write(data)
    if len(argv) == 5:
        write_png(argv[4], render(data))
    print('%s: %d characters, %d bytes (%d blocks)'
          % (argv[2], data[8], len(data), (len(data) + 253) // 254))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
