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

"""The splash screen SLICE, SPLICE, SPELL, DICT and CONV show as they start,
if the file SPLASH is on their drive (show_splash in t_common.asm): run in
the simulator, which notes at every jiffy what the video chip shows."""
import sys, os, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tools'))
sys.path.insert(0, os.path.dirname(__file__))
from test_vi64 import P, NAME, check, eq, FAILS
from test_tools import asc, seq, got, lines
from harness import parse_keys, ROOT
from c64sim import C64, Drive, DFile, Idle, Halt
import mksplash

TOOLS = ('slice', 'splice', 'spell', 'dict', 'conv')
TITLES = {'slice': 'slice: cut a seq file', 'splice': 'splice: join name01',
          'spell': 'spell: check the words', 'dict': 'dict: browse the dictionary',
          'conv': 'conv: convert a text file.'}
SPLASH = open(os.path.join(ROOT, 'out/splash.prg'), 'rb').read()
SPLASH_SCREEN, SPLASH_CHARS = 0xc000, 0xc800
SHOWN = 0                           # CIA 2's bank bits for bank 3
SPLASH_VIC_SETUP = 0x02
JIFFIES = 180


class Run:
    """one tool on a fresh C64, up to its first question"""
    def __init__(self, tool, drive, keys='', keys_waiting=0, dev=8, more=()):
        self.d = drive
        self.m = C64(drive)
        for d2 in more:
            self.m.add_drive(d2)
        self.m.mem[0xba] = dev
        self.out = bytearray()
        orig = self.m.screen_out
        def so(ch):
            self.out.append(ch)
            orig(ch)
        self.m.screen_out = so
        self.m.mem[0x0801:0xa000] = bytes([0x5a]) * (0xa000 - 0x0801)
        self.m.load_prg(open(os.path.join(ROOT, 'out/%s.prg' % tool), 'rb').read())
        self.m.vic_samples = []
        self.m.mem[0xc6] = keys_waiting
        self.m.keys.extend(parse_keys(keys))
        self.done = False
        self._go(lambda: self.m.sys(2061, 400_000_000))

    def _go(self, f):
        try:
            f()
        except Idle:
            pass
        except Halt:
            self.done = True

    def keys(self, k):
        self.m.keys.extend(parse_keys(k))
        self._go(lambda: self.m.resume(400_000_000))
        return self

    def shown(self):
        """the jiffies the splash screen was on, as samples"""
        return [s for s in self.m.vic_samples if s[0] == SHOWN]

    def text(self):
        return asc(self.out)


def with_splash(data=SPLASH, name=b'SPLASH', ftype='PRG'):
    d = Drive()
    d.files[name] = DFile(ftype, data)
    return d


def check_after(r, tool):
    """the video chip, the colours and the text screen are as before"""
    m = r.m
    eq(m.mem[0xdd00] & 3, 3, tool + ': back to bank 0')
    eq(m.mem[0xd018], 0x15, tool + ': the text screen again')
    eq((m.mem[0xd020] & 15, m.mem[0xd021] & 15), (14, 6), tool + ': its colours again')
    check(TITLES[tool] in r.text(), tool + ': starts after it: ' + r.text()[:80])
    check(not r.done, tool + ': waits for its first answer')


def t_each_tool_shows_it():
    want = mksplash.decode(SPLASH)
    for tool in TOOLS:
        r = Run(tool, with_splash())
        shown = r.shown()
        check(JIFFIES - 2 <= len(shown) <= JIFFIES + 2,
              '%s: shown for 3 seconds: %d jiffies' % (tool, len(shown)))
        check(all(s[1:4] == (SPLASH_VIC_SETUP, want['border'], want['background']) for s in shown),
              tool + ': the picture, in its colours')
        colours = shown[0][4] if shown else b''
        bad = [i for i, c in want['colour_ram'].items() if colours[i:i + 1] != bytes([c])]
        eq(bad[:5], [], tool + ': colour memory holds the characters\' colours')
        eq(bytes(r.m.mem[SPLASH_SCREEN:SPLASH_SCREEN + 1000]), want['screen'][:1000],
           tool + ': the picture on its screen')
        eq(bytes(r.m.mem[SPLASH_CHARS:SPLASH_CHARS + len(want['chars'])]), want['chars'],
           tool + ': its characters')
        check(('load', b'SPLASH') in r.d.log, tool + ': SPLASH loaded')
        check_after(r, tool)
        check(not r.shown()[-1:] or r.m.vic_samples[-1][0] == 3, tool + ': not shown at the end')


def t_without_the_file():
    for tool in TOOLS:
        d = Drive()
        r = Run(tool, d)
        eq(r.shown(), [], tool + ': no splash screen')
        check(len(r.m.vic_samples) < JIFFIES // 4, '%s: starts at once: %d jiffies'
              % (tool, len(r.m.vic_samples)))
        eq(d.err[0], 0, tool + ': the drive\'s "file not found" read (its light stops)')
        check_after(r, tool)


def t_a_key_ends_it():
    for tool in ('slice', 'conv'):
        r = Run(tool, with_splash(), keys_waiting=1)
        check(len(r.shown()) <= 2, '%s: a key ends it: %d jiffies' % (tool, len(r.shown())))
        eq(r.m.mem[0xc6], 0, tool + ': the key is dropped')
        check_after(r, tool)
    # the tool works as usual afterwards
    d = with_splash()
    seq(d, 'notes', lines(25))
    r = Run('slice', d, keys_waiting=1)
    r.keys('notes{ret}{ret}10{ret}')
    check(r.done, 'slice ran to its end: ' + r.text()[-120:])
    eq([got(d, 'notes%02d' % i) is not None for i in (1, 2, 3, 4)], [True, True, True, False],
       'three parts')


def t_after_it_the_tools_work():
    d = with_splash()
    seq(d, 'notes', lines(25))
    r = Run('slice', d)
    r.keys('notes{ret}{ret}10{ret}')
    check(r.done, 'slice ran to its end: ' + r.text()[-120:])
    eq(sum(got(d, 'notes%02d' % i) is not None for i in range(1, 6)), 3, 'slice: three parts')
    del d.files[NAME('notes')]
    r = Run('splice', d)
    r.keys('notes{ret}{ret}')
    check(r.done, 'splice ran to its end: ' + r.text()[-120:])
    eq(got(d, 'notes'), lines(25), 'splice: the file again')
    r = Run('conv', d)
    check(len(r.shown()) >= JIFFIES - 2, 'conv: the splash screen first')


def t_files_that_are_not_shown():
    good = bytearray(SPLASH)
    body = 2                        # past the load address
    cases = {
        'another mark': good[:body] + b'SPX\x01' + good[body + 4:],
        'version 2': good[:body] + b'SPL\x02' + good[body + 4:],
        'one byte short': good[:-1],
        'one byte more': good + b'\0',
        'no characters': good[:body + 6] + b'\0' + good[body + 7:],
        'too wide': good[:body + 7] + bytes([40 - good[body + 9] + 1]) + good[body + 8:],
        'too high': good[:body + 8] + bytes([25 - good[body + 10] + 1]) + good[body + 9:],
        'column past 255': good[:body + 7] + bytes([250]) + good[body + 8:],
        'no width': good[:body + 9] + b'\0' + good[body + 10:],
        'just a header': good[:body + 5],
    }
    for what, data in cases.items():
        r = Run('slice', with_splash(bytes(data)))
        eq(r.shown(), [], what + ': not shown')
        check_after(r, 'slice')
        if what not in ('one byte short', 'one byte more'):
            eq(set(r.m.mem[0xd800:0xdbe8]), {14}, what + ': colour memory untouched')
    r = Run('slice', with_splash(ftype='SEQ'))
    eq(r.shown(), [], 'a SEQ file named splash: not shown')
    check_after(r, 'slice')


def t_from_the_tools_drive():
    d8, d9 = Drive(8), Drive(9)
    d9.files[b'SPLASH'] = DFile('PRG', SPLASH)
    r = Run('dict', d8, dev=9, more=(d9,))
    check(len(r.shown()) >= JIFFIES - 2, 'loaded from drive 9: its SPLASH')
    check(('load', b'SPLASH') in d9.log and ('load', b'SPLASH') not in d8.log, 'asked drive 9')


def t_mksplash():
    """the file made from the picture shows the picture"""
    w, h, rows = mksplash.read_png(os.path.join(ROOT, 'brand/splash.png'))
    eq((w, h), (320, 200), 'the picture is a full screen')
    shown = mksplash.render(SPLASH, scale=1)
    eq(shown == rows, True, 'the C64 shows the picture as it is drawn')
    eq(len(SPLASH) <= 2 + 0x2000, True, 'at most 8 KB')
    bad = [list(r) for r in rows]
    bad[3][3] = mksplash.PALETTE[2]       # a second colour in a white cell
    bad[3][4] = mksplash.PALETTE[1]
    try:
        mksplash.encode(bad)
        check(False, 'two colours in a cell refused')
    except mksplash.SplashError as e:
        check('one colour' in str(e) or 'colours' in str(e), str(e))


def vi64_start(background):
    """vi64's start screen on a background of that colour"""
    m = C64(Drive())
    m.mem[0xba] = 8
    m.mem[0xd021] = 0xf0 | background
    m.load_prg(open(os.path.join(ROOT, 'out/vi64.prg'), 'rb').read())
    try:
        m.sys(2061)
    except Idle:
        pass
    return m


def t_vi64_start_screen():
    """no splash screen: the copyright line, with P, R and D in colour"""
    row, column = 4, 2
    for background, want in ((6, (2, 5, 14)), (0, (2, 5, 6)), (2, (10, 5, 6)), (5, (2, 13, 6))):
        m = vi64_start(background)
        line = m.screen_lines()[row]
        eq(line[column:].rstrip().lower(), '(c) 2026 prd labs, gpl v3 or later', 'the copyright line')
        at = 0xd800 + row * 40 + column
        colours = [m.mem[at + i] & 15 for i in range(34)]
        eq(tuple(colours[9:12]), want, 'P, R and D on background %d' % background)
        eq(set(colours[:9] + colours[12:]), {14}, 'the rest in the text colour')
        eq(m.vic_samples, None, 'no splash screen')
        check(('load', b'SPLASH') not in m.drive.log, 'vi64 does not look for SPLASH')


ALL = [v for k, v in sorted(globals().items()) if k.startswith('t_')]
if __name__ == '__main__':
    sel = sys.argv[1:]
    for t in ALL:
        if sel and not any(x in t.__name__ for x in sel):
            continue
        n = len(FAILS)
        t0 = time.time()
        try:
            t()
        except Exception as ex:
            import traceback; traceback.print_exc()
            FAILS.append('%s: exception %s' % (t.__name__, ex))
        print('%-36s %s  (%.0fs)' % (t.__name__, 'ok' if len(FAILS) == n else 'FAILED', time.time() - t0))
    print('\n%d failures' % len(FAILS))
    sys.exit(1 if FAILS else 0)
