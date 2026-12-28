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

"""SPELL and DICT, the dictionary tools: run in the simulator on one C64
(so the dictionary's place in RAM and the REU's contents carry over from
run to run, as they do on a real machine), with vi64 making and reading
the caches SPELL works on."""
import sys, os, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'tools'))
sys.path.insert(0, os.path.dirname(__file__))
from test_vi64 import P, NAME, check, eq, FAILS
from harness import Ed, parse_keys, load_syms, ROOT
from c64sim import C64, Drive, Idle, Halt
import test_chains

DICT_DIR = P('dict')
VI = load_syms('vi64')
REVERSED_SPACE = '\u2588'           # how screen_lines shows a reversed blank


class VI64Syms:
    sym = VI


class Machine:
    """One C64 that runs the programs one after another."""
    def __init__(self, drive, reu=None, more=()):
        self.d = drive
        self.m = C64(drive, reu_size=reu)
        for d2 in more:
            self.m.add_drive(d2)
        self.m.mem[0xba] = 8
        self.out = bytearray()
        orig = self.m.screen_out

        def so(ch):
            self.out.append(ch)
            orig(ch)
        self.m.screen_out = so
        self.done = True

    def run(self, prog, keys='', dev=8):
        assert self.done, 'the last program has not ended'
        self.out = bytearray()
        self.m.mem[0xba] = dev
        self.m.load_prg(open(os.path.join(ROOT, 'out/%s.prg' % prog), 'rb').read())
        self.m.keys.extend(parse_keys(keys))
        self.done = False
        self._go(lambda: self.m.sys(2061, 400_000_000))
        return self

    def keys(self, k):
        assert not self.done, 'the program has ended'
        self.m.keys.extend(parse_keys(k))
        self._go(lambda: self.m.resume(400_000_000))
        return self

    def _go(self, f):
        try:
            f()
        except Idle:
            pass
        except Halt:
            self.done = True

    def text(self):
        from test_tools import asc
        return asc(self.out)

    def screen(self):
        return '\n'.join(l.rstrip() for l in self.m.screen_lines())

    def vi(self, name, keys=':q{ret}'):
        """vi64 on this machine (with its REU, if any)"""
        self.run('vi64', name + '{ret}' + keys)
        check(self.done, 'vi64 quits (%s): %s' % (name, self.screen()[:200]))
        return self


def make_dict(d, words, path=DICT_DIR, sort=True):
    """letter files of the words, in folder path"""
    d.mkdir(path)
    by = {}
    for w in words:
        by.setdefault(w[0], []).append(w)
    for letter, ws in by.items():
        if sort:
            ws = sorted(ws)
        d.put_seq(P(letter), P(''.join(w + '\r' for w in ws)), path=path)


def letter(d, l, path=DICT_DIR):
    v = d.get(P(l), path=path)
    return None if v is None else v.decode('latin-1').lower().split('\r')[:-1]


def cache_text(d, name, tag):
    return test_chains.check_cache_file(VI64Syms, d, name, tag)


def vi_saved(d, name):
    """open the file in vi64, :w, and return what it wrote"""
    e = Ed(d, reu=None)
    e.open(name)
    st = e.status()
    e.keys(':w{ret}:q{ret}')
    return d.get(P(name)), st


def doc(d, name, text, cache=True):
    d.put_seq(P(name), P(text))
    if cache:
        e = Ed(d, reu=None)
        e.open(name)
        e.keys(':q{ret}')


def spell(mc, name, keys='', place='#8 //dict/:{ret}', prog='spell'):
    return mc.run(prog, place + name + '{ret}' + keys)


def opens_of_letters(d):
    """the letter files SPELL or DICT opened to read (logical file 2)"""
    return [l for l in d.log if l[0] == 'open' and l[1] == 2]


WORDS = ['the', 'cat', 'sat', 'on', 'mat', 'dog', 'ate', 'food', 'and', 'a']


# ------------------------------------------------------------------ spell
def t_spell_change_and_add():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'notes', 'the cat sat on teh mat\rThe dog ate the cat\'s fud.\r')
    mc = Machine(d)
    spell(mc, 'notes')
    check('unknown: teh' in mc.screen(), 'stops at teh:\n' + mc.screen())
    check('line 1 of 2' in mc.screen(), 'line number')
    mc.keys('c{del}{del}{del}the{ret}')
    check("unknown: cat's" in mc.screen(), "then cat's:\n" + mc.screen())
    mc.keys('a')
    check('unknown: fud' in mc.screen(), 'then fud:\n' + mc.screen())
    mc.keys('c{del}{del}{del}food{ret}')
    check(mc.done, 'done: ' + mc.screen())
    s = mc.screen()
    check('2 changed, 1 added, 0 skipped' in s, s)
    check(':w saves them' in s, s)
    eq(cache_text(d, 'notes', 'spell'), P("the cat sat on the mat\rThe dog ate the cat's food.\r"),
       'the cache holds the corrections')
    eq(letter(d, 'c'), ['cat', "cat's"], 'added to c (at its end)')
    hdr = d.files[P('notes.vr')].records[0]
    eq((hdr[15], hdr[16]), (1, 1), 'header: clean, modified')
    saved, st = vi_saved(d, 'notes')
    check('modified' in st, 'vi64 sees the changes as unsaved: ' + st)
    eq(saved, P("the cat sat on the mat\rThe dog ate the cat's food.\r"), ':w in vi64 saves them')
    eq(mc.m.mem[0x01], 0x37, 'BASIC ROM back')
    check(mc.m.lfs == {} and not d.ch, 'all files closed')


def t_spell_skip_everywhere_and_change_everywhere():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'foo the foo\rbar cat bar\rbar foo baz\r')
    mc = Machine(d)
    spell(mc, 'n')
    check('unknown: foo' in mc.screen() and 'line 1 of 3' in mc.screen(), mc.screen())
    mc.keys('s')                               # foo skipped everywhere
    check('unknown: bar' in mc.screen() and 'line 2 of 3' in mc.screen(), mc.screen())
    mc.keys('r{del}{del}{del}bax{ret}')        # bar -> bax everywhere
    check('unknown: baz' in mc.screen() and 'line 3 of 3' in mc.screen(),
          'the other bars changed without asking:\n' + mc.screen())
    mc.keys('{ret}')
    check(mc.done, 'done')
    check('3 changed, 0 added, 2 skipped' in mc.screen(), mc.screen())
    eq(cache_text(d, 'n', 'everywhere'), P('foo the foo\rbax cat bax\rbax foo baz\r'), 'text')


def t_spell_words_and_case():
    d = Drive()
    make_dict(d, WORDS + ["don't", 'its'])
    # capitals, apostrophes inside and around, digits, one letter, too long, symbols
    doc(d, 'w', "THE Cat 'its' don't x c64 1541 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa on-the-mat\r"
                "Zebra.\r")
    mc = Machine(d)
    spell(mc, 'w')
    check('unknown: Zebra' in mc.screen(), 'only Zebra is unknown:\n' + mc.screen())
    mc.keys('a')
    check(mc.done, 'done')
    eq(letter(d, 'z'), ['zebra'], 'added in small letters')


def t_spell_add_all():
    d = Drive()
    make_dict(d, ['the'])
    doc(d, 'n', 'the quick brown fox\rjumps over the lazy dog\r')
    mc = Machine(d)
    spell(mc, 'n')
    check('unknown: quick' in mc.screen(), mc.screen())
    mc.keys('A')
    check('add every unknown word' in mc.screen(), mc.screen())
    mc.keys('y')
    check(mc.done, 'no more stops: ' + mc.screen())
    check('0 changed, 7 added' in mc.screen(), mc.screen())
    got = sorted(sum((letter(d, l) or [] for l in 'abcdefghijklmnopqrstuvwxyz'), []))
    eq(got, sorted(['the', 'quick', 'brown', 'fox', 'jumps', 'over', 'lazy', 'dog']), 'all added')
    mc.run('spell', '{ret}n{ret}')             # again: the place is offered; all known
    check(mc.done, 'nothing unknown the second time: ' + mc.screen())


def t_spell_quit_keeps_work():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'teh cat\rzzz qqq\rmore\r')
    mc = Machine(d)
    spell(mc, 'n')
    mc.keys('c{del}{del}{del}the{ret}')
    check('unknown: zzz' in mc.screen(), mc.screen())
    mc.keys('a')
    mc.keys('q')
    check(mc.done, 'q ends it')
    eq(letter(d, 'z'), ['zzz'], 'the word added before q is saved')
    eq(letter(d, 'q'), None, 'qqq was not reached')
    hdr = d.files[P('n.vr')].records[0]
    eq(hdr[15], 1, 'the header is clean again')
    eq(cache_text(d, 'n', 'quit'), P('the cat\rzzz qqq\rmore\r'), 'text')


def t_spell_line_grows_and_shrinks():
    """a change that makes a line need another record (LINE_MULTI set),
    and a word taken out of a long line"""
    d = Drive()
    make_dict(d, ['xx', 'yy', 'end', 'word'])
    doc(d, 'n', 'xx ' * 12 + 'qq\r' + 'yy ' * 20 + 'zz ' + 'yy ' * 20 + 'end\r' + 'word\r')
    mc = Machine(d)
    spell(mc, 'n')
    check('unknown: qq' in mc.screen(), mc.screen())
    mc.keys('c{del}{del}' + 'a' * 20 + '{ret}')     # 38 -> 56 characters: two records
    check('unknown: zz' in mc.screen(), 'the new text is not checked:\n' + mc.screen())
    mc.keys('c{del}{del}{ret}')                # the word goes
    check(mc.done, 'done: ' + mc.screen())
    l1 = 'xx ' * 12 + 'a' * 20
    l2 = 'yy ' * 20 + ' ' + 'yy ' * 20 + 'end'
    eq(cache_text(d, 'n', 'grown and shrunk'), P(l1 + '\r' + l2 + '\r' + 'word\r'), 'text')
    saved, st = vi_saved(d, 'n')
    eq(saved, P(l1 + '\r' + l2 + '\r' + 'word\r'), 'vi64 reads it')


def t_spell_record_freed():
    d = Drive()
    make_dict(d, ['ok'])
    doc(d, 'n', 'ok ' * 13 + 'qqqq\r' + 'ok\r')    # 43 characters: 2 records
    mc = Machine(d)
    spell(mc, 'n')
    mc.keys('c{del}{del}{del}{del}{ret}')      # 39: 1 record
    check(mc.done, 'done')
    eq(cache_text(d, 'n', 'freed'), P('ok ' * 13 + '\r' + 'ok\r'), 'text')
    hdr = d.files[P('n.vr')].records[0]
    eq(hdr[9] | hdr[10] << 8, 1, 'one record on the free stack')
    e = Ed(d, reu=None)                        # vi64 uses it again
    e.open('n')
    e.keys('Gonew line{esc}:w{ret}:q{ret}')
    eq(cache_text(d, 'n', 'reused'), P('ok ' * 13 + '\r' + 'ok\rnew line\r'), 'after vi64 adds a line')


def t_spell_free_stack_appends():
    """vi64 left records on the free stack: SPELL adds to its last record"""
    d = Drive()
    make_dict(d, ['ok', 'gone'])
    doc(d, 'n', ''.join('gone %d\r' % i for i in range(3)) + 'ok ' * 13 + 'qqqq\r')
    e = Ed(d, reu=None)
    e.open('n')
    e.keys('3dd:q!{ret}')                      # records freed, unsaved
    hdr = d.files[P('n.vr')].records[0]
    n0 = hdr[9] | hdr[10] << 8
    check(n0 >= 1, 'vi64 freed records: %d' % n0)
    mc = Machine(d)
    spell(mc, 'n')
    check('unknown: qqqq' in mc.screen(), mc.screen())
    mc.keys('c{del}{del}{del}{del}{ret}')
    check(mc.done, 'done')
    hdr = d.files[P('n.vr')].records[0]
    eq(hdr[9] | hdr[10] << 8, n0 + 1, 'one more on the free stack')
    eq(cache_text(d, 'n', 'appended'), P('ok ' * 13 + '\r'), 'text')


def t_spell_free_stack_new_record():
    """the free stack's last record is full: a new one is taken"""
    d = Drive()
    make_dict(d, ['ok'])
    doc(d, 'n', ''.join(('ok ' * 13 + 'qq%s\r') % c for c in 'abcdefghijklmnopqrstuvwxy'))
    mc = Machine(d)
    spell(mc, 'n')
    for i in range(25):                        # 25 lines lose their second record
        mc.keys('c{del}{del}{del}{del}{ret}')
    check(mc.done, 'done: ' + mc.screen())
    hdr = d.files[P('n.vr')].records[0]
    eq(hdr[9] | hdr[10] << 8, 25, '25 records on the free stack')
    eq(cache_text(d, 'n', 'two records'), P(('ok ' * 13 + '\r') * 25), 'text')
    saved, st = vi_saved(d, 'n')
    eq(saved, P(('ok ' * 13 + '\r') * 25), 'vi64 reads it')


def t_spell_too_long():
    d = Drive()
    make_dict(d, ['ok'])
    doc(d, 'n', 'ok ' * 77 + 'qq\r')           # 233 characters
    mc = Machine(d)
    spell(mc, 'n')
    check('unknown: qq' in mc.screen(), mc.screen())
    mc.keys('c' + 'x' * 10 + '{ret}')          # 233 - 2 + 12 = 243 > 240
    check('too long' in mc.screen(), mc.screen())
    mc.keys('c{del}{del}xxxxxxx{ret}')         # 240: fits
    check(mc.done, 'done: ' + mc.screen())
    eq(cache_text(d, 'n', 'too long'), P('ok ' * 77 + 'xxxxxxx\r'), 'text')


def t_spell_no_cache_and_refusals():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'plain', 'teh\r', cache=False)
    mc = Machine(d)
    spell(mc, 'plain')
    check('has no vi64 cache' in mc.text(), mc.text())
    check(not mc.done, 'asks again')
    mc.keys('{ret}')
    check(mc.done, 'an empty line leaves')
    doc(d, 'u', 'teh\r')                       # an unclean cache
    d.files[P('u.vr')].records[0][15] = 0
    spell(mc, 'u', place='{ret}')
    check('did not close its cache' in mc.text(), mc.text())
    mc.keys('{ret}')
    doc(d, 'v', 'teh\r')                       # another file's cache under this name
    d.files[P('w.vr')] = d.files[P('v.vr')]
    d.put_seq(P('w'), P('x\r'))
    spell(mc, 'w', place='{ret}')
    check('not its vi64 cache' in mc.text(), mc.text())
    mc.keys('{ret}')
    check(mc.done, 'done')


def t_spell_place_kept_in_ram():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'teh cat\r')
    mc = Machine(d)
    spell(mc, 'n', 'q')
    check(mc.done, 'first run')
    eq(bytes(mc.m.under_kernal(0xff00, 4)), P('vdic'), 'the place is in the RAM under the KERNAL')
    mc.run('spell', '')
    check('dictionary: #8 //dict/:' in mc.screen(), 'offered:\n' + mc.screen())
    mc.keys('{ret}n{ret}')
    check('unknown: teh' in mc.screen(), 'RETURN takes it: ' + mc.screen())
    mc.keys('q')
    mc.vi('n')                                 # vi64 and slice leave it alone
    mc.run('slice', 'n{ret}{ret}1{ret}')
    check(mc.done, 'slice ran')
    mc.run('spell', '')
    check('dictionary: #8 //dict/:' in mc.screen(), 'still offered after vi64 and slice:\n' + mc.screen())
    mc.keys('{ret}{ret}')
    check(mc.done, 'quit')


def t_spell_dictionary_on_other_drive():
    d8, d9 = Drive(8), Drive(9)
    make_dict(d9, WORDS, path=P('words'))
    doc(d8, 'n', 'teh cat\rzzz\r')
    mc = Machine(d8, more=[d9])
    spell(mc, 'n', place='#9 //words/:{ret}')
    check('unknown: teh' in mc.screen(), mc.screen())
    mc.keys('{ret}a')
    check(mc.done, 'done')
    eq(d9.get(P('z'), path=P('words')), P('zzz\r'), 'added on drive 9, in its folder')
    check(mc.m.lfs == {} and not d8.ch and not d9.ch, 'all files closed')


def t_spell_no_folder():
    d = Drive()
    doc(d, 'n', 'teh\r')
    mc = Machine(d)
    spell(mc, 'n', place='#8 //nothere/:{ret}')
    check('39,PATH NOT FOUND' in mc.screen(), mc.screen())
    check(mc.done, 'leaves')


def t_spell_rounds():
    """a word table too small for all the words: rounds of fewer letters
    (spell_small: a table of 768 bytes)"""
    d = Drive()
    words = ['%s%s%s' % (a, b, b) for a in 'abcdefghijklmnopqrstuvwxyz' for b in 'abcdefgh']
    known = [w for i, w in enumerate(words) if i % 3]
    make_dict(d, known)
    text = '\r'.join(' '.join(words[i:i + 8]) for i in range(0, len(words), 8)) + '\r'
    doc(d, 'n', text)
    mc = Machine(d)
    mc.run('spell_small', '#8 //dict/:{ret}n{ret}')
    seen = []
    rounds = 0
    while not mc.done:
        rounds += mc.text().count('reading n')
        mc.out = bytearray()
        s = mc.screen()
        w = [l for l in s.split('\n') if l.startswith('unknown: ')]
        check(w, 'a stop: ' + s)
        if not w:
            break
        seen.append(w[0][9:].strip())
        mc.keys('a')
    rounds += mc.text().count('reading n')
    eq(sorted(seen), sorted(w for i, w in enumerate(words) if i % 3 == 0), 'every unknown word, once')
    check(rounds > 2, 'more than one round: %d' % rounds)
    mc.run('spell', '{ret}n{ret}')
    check(mc.done, 'all known now')


def t_spell_reu_cache():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'teh cat\rthe dog\r')
    mc = Machine(d, reu=512 * 1024)
    spell(mc, 'n', 'q')
    first = len(opens_of_letters(d))
    check(first >= 2, 'letters read from the disk the first time: %d' % first)
    eq(bytes(mc.m.reu[45:47]), P('vd'), 'the cache is set up')
    del d.log[:]
    spell(mc, 'n', 'q', place='{ret}')
    eq(opens_of_letters(d), [], 'the second time from the REU')
    # a letter changed by another program (its size): read from the disk again
    d.put_seq(P('t'), P('the\rteh\r' + 'tttttt\r' * 60), path=DICT_DIR)
    del d.log[:]
    spell(mc, 'n', place='{ret}')
    check(mc.done, 'teh is in t now: no stop: ' + mc.screen())
    eq(len(opens_of_letters(d)), 1, 'only t read again: %r' % opens_of_letters(d))
    # vi64 sets the REU up for its own use: everything is read again
    mc.vi('n')
    eq(bytes(mc.m.reu[45:47]), b'\0\0', 'vi64 cleared the sentinel')
    del d.log[:]
    spell(mc, 'n', place='{ret}')
    check(len(opens_of_letters(d)) >= 2, 'read again after vi64: %d' % len(opens_of_letters(d)))
    # another dictionary place: the cache starts afresh
    make_dict(d, ['cat', 'dog', 'the', 'teh'], path=P('other'))
    del d.log[:]
    spell(mc, 'n', place='{del}' * 8 + '//other/:{ret}')
    check(mc.done, 'teh is in the other dictionary: ' + mc.screen())
    check(len(opens_of_letters(d)) >= 2, 'the other dictionary read from the disk')


def t_spell_reu_added_word_read_again():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'zzz cat\r')
    mc = Machine(d, reu=512 * 1024)
    spell(mc, 'n', 'a')
    check(mc.done, 'added')
    spell(mc, 'n', place='{ret}')
    check(mc.done, 'zzz known the next time (z read again, not the REU copy): ' + mc.screen())


def t_spell_stop_key():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', ''.join('the cat sat\r' for _ in range(100)) + 'teh\r')
    mc = Machine(d)
    spell(mc, 'n', '')
    check('unknown: teh' in mc.screen(), mc.screen())
    mc.keys('{$03}')                           # RUN/STOP at the question
    check(mc.done, 'RUN/STOP quits')
    eq(mc.m.mem[0x01], 0x37, 'BASIC ROM back')
    mc.m.stop_pressed = True                   # RUN/STOP held while the lines are read
    spell(mc, 'n', place='{ret}')
    check(mc.done, 'stopped while reading')
    check('stopped.' in mc.text(), mc.text())
    eq(mc.m.mem[0x01], 0x37, 'BASIC ROM back (2)')
    check(mc.m.lfs == {} and not d.ch, 'all files closed')


def t_spell_big_file():
    """more lines than fit one index record, many words"""
    d = Drive()
    d.total_blocks = 3000
    make_dict(d, WORDS + ['line', 'number'])
    text = ''.join('line number %s the cat sat on the mat\r' % ('one' if i == 333 else 'the') for i in range(500))
    doc(d, 'big', text)
    mc = Machine(d)
    spell(mc, 'big')
    check('unknown: one' in mc.screen() and 'line 334 of 500' in mc.screen(), mc.screen())
    mc.keys('c{del}{del}{del}the{ret}')
    check(mc.done, 'done')
    eq(cache_text(d, 'big', 'big'), P(text.replace('number one', 'number the')), 'text')


# ------------------------------------------------------------------ dict
def dict_session(d, keys, place='#8 //dict/:{ret}', reu=None, mc=None):
    mc = mc or Machine(d, reu=reu)
    mc.run('dict', place + keys)
    return mc


def rows(mc):
    return [l for l in mc.m.screen_lines()[2:23]]


def plain(row):
    """a screen row without the marks of reversed characters"""
    return row.replace('{', '').replace('}', '').replace(REVERSED_SPACE, ' ').strip()


def t_dict_browse_tidies():
    d = Drive()
    d.mkdir(DICT_DIR)
    d.put_seq(P('s'), P('sun\rsat\rSea\rsat\r\rsail\r' + 's' * 40 + '\rso'), path=DICT_DIR)
    mc = dict_session(d, 's{ret}')
    s = mc.screen()
    check('dict  s  5 words  (changed)' in s, s)
    eq([plain(r) for r in rows(mc)[:5]], ['sail', 'sat', 'sea', 'so', 'sun'], 'sorted, small letters, no doubles')
    check('{s}{a}{i}{l}' in rows(mc)[0], 'the cursor on the first: ' + rows(mc)[0])
    mc.keys('q')
    check(mc.done, 'q quits')
    eq(letter(d, 's'), ['sail', 'sat', 'sea', 'so', 'sun'], 'written back tidy')
    check(P('dict.tmp') not in d.dirs[DICT_DIR], 'no dict.tmp left')
    eq(mc.m.mem[0x01], 0x37, 'BASIC ROM back')


def t_dict_add_change_remove():
    d = Drive()
    make_dict(d, ['sun', 'sat', 'tea'])
    mc = dict_session(d, 's{ret}')
    mc.keys('asmile{ret}')
    check('added.' in mc.screen(), mc.screen())
    check('{s}{m}{i}{l}{e}' in rows(mc)[1], 'the cursor on smile')
    mc.keys('asun{ret}')
    check('already there.' in mc.screen(), mc.screen())
    check('{s}{u}{n}' in rows(mc)[2], 'the cursor on sun')
    mc.keys('{up}{up}d')
    check('remove sat (y/n)?' in mc.screen(), mc.screen())
    mc.keys('y')
    eq([plain(r) for r in rows(mc)[:3]], ['smile', 'sun', ''], 'sat removed')
    mc.keys('c{del}{del}{del}{del}{del}smiles{ret}')
    eq([plain(r) for r in rows(mc)[:3]], ['smiles', 'sun', ''], 'changed')
    mc.keys('atoast{ret}')                     # another letter: s is written, t shown
    check('dict  t  2 words' in mc.screen(), mc.screen())
    eq(letter(d, 's'), ['smiles', 'sun'], 's written when t was chosen')
    mc.keys('c{del}{del}{del}{del}{del}bread{ret}')
    check('dict  b  1 words' in mc.screen(), mc.screen())
    eq(letter(d, 't'), ['tea'], 't written')
    mc.keys('dy')
    check('dict  b  0 words' in mc.screen(), mc.screen())
    mc.keys('q')
    check(mc.done, 'quit')
    eq(letter(d, 'b'), None, 'an empty letter has no file')
    eq(sorted(d.dirs[DICT_DIR]), [P('s'), P('t')], 'files')


def m_word(i):
    """the i-th of 100 words starting with m, in order: maa, mab ..."""
    return 'm' + 'abcdefghij'[i // 10] + 'abcdefghij'[i % 10]


def reversed_word(w):
    return ''.join('{%s}' % c for c in w)


def t_dict_find_letter_and_pages():
    d = Drive()
    make_dict(d, [m_word(i) for i in range(100)] + ['apple'])
    mc = dict_session(d, 'm{ret}')
    s = mc.screen()
    check('dict  m  100 words' in s, s)
    mc.keys('+')
    check(reversed_word(m_word(21)) in mc.screen(), 'a page on: ' + mc.screen())
    mc.keys('-')
    check(reversed_word(m_word(0)) in mc.screen(), 'a page back')
    mc.keys('/mf{ret}')
    check(reversed_word(m_word(50)) in mc.screen(), 'found mfa: ' + mc.screen())
    mc.keys('{down}{down}')
    check(reversed_word(m_word(52)) in mc.screen(), 'two down')
    mc.keys('{home}')
    check(reversed_word(m_word(0)) in rows(mc)[0], 'home')
    mc.keys('la{ret}')
    check('dict  a  1 words' in mc.screen(), mc.screen())
    mc.keys('/mjj{ret}')
    check('dict  m' in mc.screen() and reversed_word(m_word(99)) in mc.screen(),
          'find in another letter: ' + mc.screen())
    mc.keys('{down}')
    check(reversed_word(m_word(99)) in mc.screen(), 'the last word: no further')
    mc.keys('q')
    check(mc.done, 'quit')


def t_dict_bad_words():
    d = Drive()
    make_dict(d, ['sun'])
    mc = dict_session(d, 's{ret}')
    mc.keys('asun day{ret}')
    check("letters and ' only" in mc.screen(), mc.screen())
    mc.keys("a'sun{ret}")
    check("letters and ' only" in mc.screen(), mc.screen())
    mc.keys("asun's{ret}")
    check('added.' in mc.screen(), mc.screen())
    mc.keys('q')
    eq(letter(d, 's'), ['sun', "sun's"], 'apostrophes kept')


def t_dict_reu_copy_used_by_spell():
    d = Drive()
    make_dict(d, ['cat'])
    doc(d, 'n', 'cat tiger\r')
    mc = Machine(d, reu=512 * 1024)
    dict_session(d, 't{ret}atiger{ret}q', mc=mc)
    check(mc.done, 'dict done')
    del d.log[:]
    mc.run('spell', '{ret}n{ret}')
    check(mc.done, 'tiger is known: ' + mc.screen())
    eq(opens_of_letters(d), [('open', 2, b'//DICT/:C,S,R')],
       'spell read t from the REU (where dict put it), c from the disk')


def t_dict_spell_added_words_sorted():
    d = Drive()
    make_dict(d, ['the', 'zoo'])
    doc(d, 'n', 'the zulu zeta\r')
    mc = Machine(d)
    spell(mc, 'n', 'aa')
    eq(letter(d, 'z'), ['zoo', 'zulu', 'zeta'], 'spell adds at the end')
    dict_session(d, 'z{ret}q', mc=mc, place='{ret}')
    eq(letter(d, 'z'), ['zeta', 'zoo', 'zulu'], 'dict puts them in order')


def t_dict_disk_full():
    """the letter cannot be written: DICT says so and stays; q again leaves,
    and the letter's file is as it was"""
    d = Drive()
    make_dict(d, ['sun', 'sat'])
    d.total_blocks = d.blocks(d.dirs[DICT_DIR][P('s')]) + 1
    d.enforce_space = True
    mc = dict_session(d, 's{ret}')
    mc.keys('a' + 's' * 30 + '{ret}')
    for i in range(12):
        mc.keys('a' + 's' * 20 + 'abcdefghijkl'[i] + '{ret}')
    d.total_blocks = d.blocks(d.dirs[DICT_DIR][P('s')])     # no room at all now
    mc.keys('q')
    check(not mc.done, 'DICT stays')
    check('not written' in mc.screen(), mc.screen())
    mc.keys('q')
    check(mc.done, 'q again leaves')
    eq(letter(d, 's'), ['sat', 'sun'], 'the letter is as it was')
    check(P('dict.tmp') not in d.dirs[DICT_DIR], 'no dict.tmp left')


def t_spell_cache_not_writable():
    d = Drive()
    make_dict(d, WORDS)
    doc(d, 'n', 'teh cat\r')
    mc = Machine(d)
    spell(mc, 'n')
    d.wp = True
    mc.keys('c{del}{del}{del}the{ret}')
    check(mc.done, 'SPELL ends')
    check('could not be written' in mc.text(), mc.text())
    check('WRITE PROTECT ON' in mc.screen(), mc.screen())
    d.wp = False
    eq(cache_text(d, 'n', 'not written'), P('teh cat\r'), 'the cache is as it was')
    check(mc.m.lfs == {} and not d.ch, 'all files closed')


# ------------------------------------------------------------------ suggestions
def suggestions_shown(mc):
    """the unknown word and the suggestions on the screen"""
    rows = mc.m.screen_lines()
    word = rows[9].strip()[len('unknown: '):] if rows[9].startswith('unknown: ') else None
    sugg = []
    for r in rows[10:14]:
        r = r.strip()
        if r[:1] in '1234' and r[1:2] == ' ':
            sugg.append(r[2:])
    return word, sugg


def osa(a, b):
    """optimal string alignment distance (changes, insertions, deletions,
    swaps of neighbours)"""
    d = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a) + 1):
        d[i][0] = i
    for j in range(len(b) + 1):
        d[0][j] = j
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            c = 0 if a[i - 1] == b[j - 1] else 1
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + c)
            if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
                d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
    return d[len(a)][len(b)]


def is_swap(a, b):
    if len(a) != len(b):
        return False
    diff = [i for i in range(len(a)) if a[i] != b[i]]
    return len(diff) == 2 and diff[1] == diff[0] + 1 and a[diff[0]] == b[diff[1]] and a[diff[1]] == b[diff[0]]


def expected_suggestions(u, letters):
    """what SPELL should suggest for unknown word u: candidates from the
    letters of its first and second characters, in letter and file
    order, ranked swap / one edit / two edits, at most 4"""
    k = 1 if len(u) <= 4 else 2
    ls = sorted({u[0]} | ({u[1]} if u[1].isalpha() else set()))
    count = {1: 0, 2: 0, 3: 0}
    kept = []
    for l in ls:
        for w in letters.get(l, []):
            if abs(len(w) - len(u)) > k:
                continue
            dist = osa(u, w)
            if dist == 0 or dist > k:
                continue
            rank = 3 if dist == 2 else (1 if is_swap(u, w) else 2)
            if rank < 3 and count[rank] >= 4:
                continue
            if rank == 3 and sum(count.values()) >= 4:
                continue
            count[rank] += 1
            kept.append((rank, w))
    out = []
    for rank in (1, 2, 3):
        for r, w in kept:
            if r == rank and w not in out and len(out) < 4:
                out.append(w)
    return out


def t_suggest_kinds():
    d = Drive()
    make_dict(d, WORDS + ['then', 'than', 'they', 'tea', 'ten', 'receive', 'separate',
                          'accommodate', 'tomorrow', 'there', 'these'])
    doc(d, 'n', 'Teh cat recieve seperate acomodate hte tomorow xyzzy\r')
    mc = Machine(d)
    spell(mc, 'n')
    got = []
    while not mc.done:
        got.append(suggestions_shown(mc))
        mc.keys('{ret}')
    eq(got, [('Teh', ['the', 'tea', 'ten']),               # a swap first
             ('recieve', ['receive']),                      # a swap
             ('seperate', ['separate']),                    # a change
             ('acomodate', ['accommodate']),                # two letters missing
             ('hte', ['the']),                              # the first two swapped
             ('tomorow', ['tomorrow']),                     # one missing
             ('xyzzy', [])], 'suggestions')
    spell(mc, 'n', place='{ret}')
    for i in range(7):
        mc.keys('{ret}')
    check(mc.done, 'done')
    d2 = Drive()
    make_dict(d2, ['the'])
    doc(d2, 'n', 'xyzzy\r')
    mc = Machine(d2)
    spell(mc, 'n')
    check('no close words in the dictionary.' in mc.screen(), mc.screen())


def t_suggest_short_words_one_edit():
    d = Drive()
    make_dict(d, ['cart', 'card', 'cab', 'cards', 'carton', 'cartons'])
    doc(d, 'n', 'carx cartonx\r')                     # 4 letters: 1 edit; 7: 2 edits
    mc = Machine(d)
    spell(mc, 'n')
    eq(suggestions_shown(mc), ('carx', ['card', 'cart']), 'a short word: one edit only (not cab, cards)')
    mc.keys('{ret}')
    eq(suggestions_shown(mc), ('cartonx', ['carton', 'cartons']), 'a longer word: two edits')


def t_suggest_four_nearest():
    d = Drive()
    far = ['abcxyz', 'abxdez']                        # two edits from abcdez
    near = ['abcdea', 'abcdeb', 'abcdec', 'abcded', 'abcdee']
    make_dict(d, far + near + ['bacdez'])
    doc(d, 'n', 'abcdez\r')
    mc = Machine(d)
    spell(mc, 'n')
    word, sugg = suggestions_shown(mc)
    eq(sugg, ['bacdez', 'abcdea', 'abcdeb', 'abcdec'],
       'the swap (found last, in b) first, then single edits: ' + repr(sugg))
    d = Drive()
    make_dict(d, ['abcxyz', 'abcdea', 'bacdez'])
    doc(d, 'n', 'abcdez\r')
    mc = Machine(d)
    spell(mc, 'n')
    word, sugg = suggestions_shown(mc)
    eq(sugg, ['bacdez', 'abcdea', 'abcxyz'], 'a swap (from b), a change, then two edits')


def t_suggest_take():
    d = Drive()
    make_dict(d, WORDS + ['tea', 'ten'])
    doc(d, 'n', 'Teh TEH teh cat\rteh dog\r')
    mc = Machine(d)
    spell(mc, 'n')
    eq(suggestions_shown(mc), ('Teh', ['the', 'tea', 'ten']), 'shown')
    mc.keys('1')                                    # here: The
    eq(suggestions_shown(mc)[0], 'TEH', 'the next')
    mc.keys('1')                                    # here: THE
    eq(suggestions_shown(mc)[0], 'teh', 'the next')
    mc.keys('{$21}')                                # SHIFT+1: everywhere
    check(mc.done, 'the last one was changed without asking: ' + mc.screen())
    check('4 changed' in mc.screen(), mc.screen())
    eq(cache_text(d, 'n', 'suggestions taken'), P('The THE the cat\rthe dog\r'), 'text')
    mc = Machine(d)
    doc(d, 'm', 'teh\r')
    spell(mc, 'm')
    mc.keys('5')                                    # no fifth: nothing happens
    mc.keys('4')                                    # no fourth either
    check(not mc.done and 'unknown: teh' in mc.screen(), 'still at teh')
    mc.keys('3')
    check(mc.done, 'ten taken')
    eq(cache_text(d, 'm', 'third'), P('ten\r'), 'text')


def t_suggest_matches_reference():
    """suggestions for typos of random words, compared with the same rules
    worked out in Python"""
    import random
    rnd = random.Random(64)
    abc = 'abcdef'
    words = sorted({''.join(rnd.choice(abc) for _ in range(rnd.randint(3, 8))) for _ in range(400)})
    def typo(w):
        for _ in range(rnd.choice([1, 1, 2])):
            i = rnd.randrange(len(w))
            op = rnd.choice('icds')
            if op == 'i':
                w = w[:i] + rnd.choice(abc) + w[i:]
            elif op == 'c':
                w = w[:i] + rnd.choice(abc) + w[i + 1:]
            elif op == 'd' and len(w) > 2:
                w = w[:i] + w[i + 1:]
            elif op == 's' and i + 1 < len(w):
                w = w[:i] + w[i + 1] + w[i] + w[i + 2:]
        return w
    typos = []
    for _ in range(40):
        t = typo(rnd.choice(words))
        if t not in words and t not in typos and len(t) <= 31:
            typos.append(t)
    d = Drive()
    make_dict(d, words)
    letters = {}
    for w in words:
        letters.setdefault(w[0], []).append(w)
    doc(d, 'n', '\r'.join(typos) + '\r')
    mc = Machine(d)
    spell(mc, 'n')
    seen = 0
    while not mc.done:
        u, sugg = suggestions_shown(mc)
        eq(sugg, expected_suggestions(u, letters), 'suggestions for ' + u)
        seen += 1
        mc.keys('s')
    eq(seen, len(typos), 'a stop for each typo')


def t_suggest_batches():
    """more than UNKNOWN_BATCH unknown words of one letter"""
    d = Drive()
    words = ['s%s%s%s' % (a, b, c) for a in 'abcd' for b in 'abcd' for c in 'abcde']
    make_dict(d, words)
    typos = [w + 'z' for w in words[:70]]           # each one letter too many
    doc(d, 'n', ' '.join(typos) + '\r')
    mc = Machine(d)
    spell(mc, 'n')
    n = 0
    while not mc.done:
        u, sugg = suggestions_shown(mc)
        check(u[:-1] in sugg, '%s: %r' % (u, sugg))
        n += 1
        mc.keys('s')
    eq(n, 70, 'all stopped at')


def t_suggest_reu():
    d = Drive()
    make_dict(d, WORDS + ['tea'])
    doc(d, 'n', 'teh\r')
    mc = Machine(d, reu=512 * 1024)
    spell(mc, 'n', 'q')
    del d.log[:]
    spell(mc, 'n', place='{ret}')
    eq(suggestions_shown(mc), ('teh', ['the', 'tea']), 'from the REU')
    eq(opens_of_letters(d), [], 'no letter read from the disk')
    mc.keys('q')


def t_suggest_heap_full():
    """spell_small (a 768-byte heap): the suggestions run out of room. What
    was kept is shown; a word without any shows no message that there are
    none (there may be)"""
    d = Drive()
    abc = 'abcdefghijklmnopqrstuvwxyz'
    make_dict(d, ['qqq' + x + y for x in abc for y in abc])
    doc(d, 'n', ' '.join('qqq' + x for x in abc) + '\r')
    mc = Machine(d)
    mc.run('spell_small', '#8 //dict/:{ret}n{ret}')
    eq(mc.m.mem[load_syms('spell_small')['sugg_full']], 1, 'the room ran out')
    with_sugg = without = 0
    while not mc.done:
        u, sugg = suggestions_shown(mc)
        check('no close words' not in mc.screen(), 'no "none" message when the room ran out')
        if sugg:
            with_sugg += 1
            check(all(osa(u, w) == 1 for w in sugg) and len(sugg) <= 4, '%s: %r' % (u, sugg))
        else:
            without += 1
        mc.keys('s')
    eq(with_sugg + without, 26, 'a stop for each word')


# ------------------------------------------------------------------ disk commands
def t_at_spell_goes_to_the_file():
    d = Drive()
    make_dict(d, WORDS)
    d.mkdir(P('docs'))
    d.put_seq(P('notes'), P('teh cat\r'), path=P('docs'))
    e = Ed(d, reu=None)
    e.open('//docs/:notes')
    e.keys(':q{ret}')
    mc = Machine(d)
    mc.run('spell', '#8 //dict/:{ret}@cd//docs{ret}@${ret}')
    check('"notes.vr"' in mc.text(), 'listed: ' + mc.text())
    mc.keys('notes{ret}')
    eq(suggestions_shown(mc), ('teh', ['the']), 'checked there')
    mc.keys('1')
    check(mc.done, 'done')
    eq(d.get(P('notes.vr'), path=P('docs')) is not None, True, 'the cache in the folder')
    eq(test_chains.check_cache_file(VI64Syms, Folder(d, P('docs')), 'notes', 'in docs'), P('the cat\r'), 'text')


class Folder:
    """a folder of a drive, looked at as test_chains looks at a drive"""
    def __init__(self, d, path):
        self.files = d.dirs[path]


def t_at_dictionary_prompt():
    """@md at the dictionary prompt makes the folder; the words added go there"""
    d = Drive()
    doc(d, 'n', 'zebra\r')
    mc = Machine(d)
    mc.run('spell', '@md:dict{ret}')
    eq(sorted(d.dirs), [P('dict')], 'made')
    mc.keys('#8 //dict/:{ret}n{ret}')
    check('unknown: zebra' in mc.screen(), mc.screen())
    mc.keys('a')
    check(mc.done, 'done')
    eq(letter(d, 'z'), ['zebra'], 'added in the new folder')
    mc.run('dict', '{del}' * 11 + '@$//dict/:*{ret}')   # the place offered is replaced
    check('"z"' in mc.text(), 'its letters listed: ' + mc.text())
    mc.keys('#8 //dict/:{ret}z{ret}q')
    check(mc.done, 'dict done')


def t_place_partition_and_path():
    """a partition and a path, with or without the ':' that ends a place"""
    for answer in ('3//path/dict/:', '3//path/dict/', '3//path/dict', '#8 3//path/dict  '):
        d = Drive()
        d.mkdir(P('path'))
        make_dict(d, WORDS, path=P('path/dict'))
        doc(d, 'n', 'teh cat\r')
        mc = Machine(d)
        spell(mc, 'n', place=answer + '{ret}')
        eq(suggestions_shown(mc), ('teh', ['the']), answer + ': the dictionary found')
        check(b'3//PATH/DICT/:T,S,R' in [l[2] for l in d.log if l[0] == 'open'],
              answer + ': opened as 3//path/dict/:t')
        mc.keys('1')
        check(mc.done, 'done')
        mc.run('spell', '')
        check('dictionary: #8 3//path/dict/:' in mc.screen(), answer + ': kept and offered: ' + mc.screen())
        mc.keys('{ret}{ret}')
    d = Drive()
    doc(d, 'n', 'x\r')
    mc = Machine(d)
    mc.run('spell', 'dict{ret}')
    check('a place, not a name' in mc.text(), 'a word alone is refused: ' + mc.text())
    mc.keys('3{ret}{ret}')
    check(mc.done, 'quit')
    mc.run('spell', '')
    check('dictionary: #8 3:' in mc.screen(), '"3" kept as "3:": ' + mc.screen())
    mc.keys('{ret}{ret}')
    d = Drive()
    d.mkdir(P('path'))
    make_dict(d, ['sun', 'sat'], path=P('path/dict'))
    mc = Machine(d)
    mc.run('dict', '3//path/dict{ret}s{ret}')
    check('dict  s  2 words' in mc.screen(), 'dict reads it: ' + mc.screen())
    mc.keys('asea{ret}q')
    eq(letter(d, 's', path=P('path/dict')), ['sat', 'sea', 'sun'], 'and writes it there')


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
        print('%-44s %s  (%.0fs)' % (t.__name__, 'ok' if len(FAILS) == n else 'FAILED', time.time() - t0))
    print('\n%d failures' % len(FAILS))
    sys.exit(1 if FAILS else 0)
