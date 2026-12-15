#!/usr/bin/env python3
"""TMG23: the notification card's 16 px font, turbo-px16 (derived from GNU Unifont 18.0.02), from its input to the
source, against the manager's rules (decomp dirty/emu/tmg23-notif/u16/build/BUILD16.md and u16/OBLIGATIONS.md).

R5, the table:
  - tools/font16_tables.py --check: the committed src/font-v1/font16_tables.inc and LICENSES/unifont-OFL.txt are what the
    tool makes from the pinned input under $TURBO_INPUTS/fonts/unifont-18.0.02/ (byte for byte);
  - every glyph of the uni16 table decodes, by stock LVGL's fmt_txt rules (tests/font_tables_test.py's decoder, which
    reads the emitted C text), to exactly the pixels and advance of the BDF glyph; every code point 0..0xFFFF finds a
    glyph exactly when it is on the explicit lists, tools/font16_codepoints.txt (the base list: 3,872 code points, the
    code points of today's tables) and tools/font16_additions.txt (tmg23n(4b): 422 more; fonts(2): 686 more), 4,980 in all; metrics line 18
    (a pitch of at least 17, so lines of hanzi do not touch), base 3, underline -2 / 1.
tmg23n(4b), the additions (read with this test's own reader; each block against this test's own copy of its rule):
  A1  [gb2312-level1] is exactly the GB2312 level 1 hanzi the base list lacks (380), with level 1 derived here from the
      gb18030 codec over B0A1..D7F9 (the generator uses the gb2312 codec), and the table holds all 3,755;
  A2  [symbols] is exactly this test's 18 symbols, and O6b: Unifont's 8 px ones (en dash, bullet, euro, trade mark, black
      heart, check mark) are at advance 8, the other 12 at advance 16;
  A3  [named-exceptions] is exactly this test's copy of the owner's 24 chat interjections (EXCEPTIONS-CONFIRMED.md), each
      line with its reason, none in GB2312 level 1 or the base list, the block pinned by SHA-256, and every one drawn
      from the table (U+55EF among them);
  A4  fonts(2): [latin-ext-a], [greek], [cyrillic] and [ipa] are each exactly this test's own copy of the rule (every
      assigned code point of U+0100..017F, U+0370..03FF, U+0400..04FF, U+0250..02FF that is not Mn, Me or Cf, less the
      base list), every one is in the table at advance 8, and the generator refuses a block with a mark added;
  G1  the table fits stock's fmt_txt fields: fewer than 512 cmaps and every glyph_id_start below 65,536, and the
      generator's guard refuses a table past either limit;
  G2  no selected code point is a combining or format mark (Mn, Me, Cf), and the generator refuses one that passes every
      other selection rule (U+0301, U+20DD, U+0600).
The license obligations (OBLIGATIONS.md items 1 to 6):
  O1  OFL only: the .inc, the license file, the generator, the list, the firmware README's card section and the docs'
      turbo-px16 text never name another license for the table (no GPL, no public domain, no MIT; PolyForm only in a
      sentence that says it does not apply), and nothing calls the table "Unifont 16" or GNU Unifont itself;
  O2  the .inc starts with exactly the expected header (GNU Unifont 18.0.02, the full copyright line, the OFL 1.1, a
      Modified Version named turbo-px16, derived from GNU Unifont, not GNU Unifont itself);
  O3  LICENSES/unifont-OFL.txt is exactly the expected header with the copyright notice (verbatim, read from the BDF here
      with this test's own reader, and compared with this test's own copy of the line), followed by the release's OFL
      text byte for byte (its SHA-256 pinned here); the in-image notice tft_uni16_notice is the same bytes;
  O4  the generator fails closed: a changed .bdf.gz, OFL text, tarball, an OFL text that is not the tarball's, a changed
      COPYRIGHT property and a changed code point list each stop it (run here on altered copies of the inputs);
  O5  glyphs are selected by the explicit list only: no listed code point is in the tarball's plane00-unassigned.hex,
      pua.hex or plane00-nonprinting.hex (read here), none is shaped like the hex-digit placeholder box (this test's own
      signature), none is outside plane 0 or in the private use area, and the generator refuses each of these;
  O6  the 32 code points that fw/tmg22's cjk12 (27) and lat12 (5) draw 12 px wide and turbo-px16 draws 8 px wide are at
      advance 8 (the half-width look is accepted; the layout measures with the same table).
The linked AP holding the notice (O4 of the image side) is tests/notif_card_image_test.py check 6.
R1, the system tables and the boot path:
  - lat12 and cjk12, the tables TMG22's shim installs in the 20 px default chain at every boot (and, doubled when drawn,
    in the 24 px one), are those of the tag fw/tmg22: their emitted C text equals the text of the tag's font_tables.inc (read with git show,
    never retyped), and their full digest (every glyph record, the whole bitmap, every cmap, the metrics) equals the
    digest of the tag's tables (the approach of feat/tmg23's font_tables_test.py, R1);
  - in the font module's boot path the board label's font request, the bitmap callback and a helper have fw/tmg22's text,
    and the shim, install with its helpers and tft_is_ours the text pinned in tests/font_tables_test.py: since the text
    size, the boot path puts turbo-px16 at the 18 and 20 px nodes, and the card's own font is still made at the first card;
  - the card font's constructor (tft_card16_font_new) and its template (tft_uni16_font) are named only in font_test.c,
    font_test.h, font16_tables.inc and, for the constructor, notif-v1/notif_card.c, where it is called once, inside
    notif_card_font; the lock's card-font slot is named only in lock_native.c and notif_card.c.
The card font's run-time rules (R1 to R4: lazily made, no chain, NULL-buffer-safe callback, fallback, reuse, failures)
are the host test tests/notif_card_test.c; the image test tests/notif_card_image_test.py checks on the built image that
only notif_card_font calls the constructor.

Host only; standard library only; no device I/O. Needs TURBO_INPUTS (the gate exports it) and a git checkout with the tag.

Run: TURBO_INPUTS=<inputs> python3 -I tests/font16_tables_test.py
"""
import gzip
import hashlib
import importlib.util
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unicodedata

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
REPO = os.path.normpath(os.path.join(FW, '..'))
sys.path.insert(0, os.path.join(FW, 'tools'))
import font16_tables as U  # noqa: E402  (inputs and the BDF reader; the decode and the license checks below are independent)
import font_tables as G  # noqa: E402

spec = importlib.util.spec_from_file_location('font_tables_test', os.path.join(FW, 'tests', 'font_tables_test.py'))
T = importlib.util.module_from_spec(spec)
spec.loader.exec_module(T)   # its decoder: parse_inc, glyph_id, decode, bdf_pixels

SRC = os.path.join(FW, 'src')
INC16 = os.path.join(SRC, 'font-v1', 'font16_tables.inc')
INC = os.path.join(SRC, 'font-v1', 'font_tables.inc')
LIC = os.path.join(SRC, 'font-v1', 'LICENSES', 'unifont-OFL.txt')
LIST = os.path.join(FW, 'tools', 'font16_codepoints.txt')
ADDITIONS = os.path.join(FW, 'tools', 'font16_additions.txt')
TMG22_TAG = 'fw/tmg22'
# the build commit RELEASE.md names for fw/tmg22 (git rev-parse fw/tmg22^{commit}, 2026-12-08). R1 reads this commit, not
# the tag, so a moved or re-created local tag cannot change the baseline; tag_pin_check() fails if the tag points elsewhere
TMG22_COMMIT = '3774e9893c9783be3ec4e74579c29cf7e583958e'
TMG22_INC = 'firmware/src/font-v1/font_tables.inc'
TMG22_FONT_TEST = 'firmware/src/font-v1/font_test.c'
CHAIN = ('lat12', 'cjk12')
BOOT_PATH = ('tft_glyph_bitmap', 'tft_stock_value', 'tft_board_font')   # the other three: T.BOOT_PATH_TEXT24
# This test's own copies (the manager's licence check quotes the line; OBLIGATIONS.md items 2 and 3).
COPYRIGHT_LINE = ('Copyright (C) 1998-2026 Roman Czyborra, Paul Hardy, Qianqian Fang, Andrew Miller, Johnnie Weaver, '
                  'David Corbett, Ælla Chiana Moskopp, Rebecca Bettencourt, Minseo Lee, Ho-Seok Ee, et al.')
OFL_SHA256 = '869692af094c57fb7258c57fe26820c759319603321d0ffeb278de3651763ded'
LICENSE_HEADER = (
    'turbo-px16 is derived from GNU Unifont 18.0.02 (https://unifoundry.com/unifont/, '
    'https://ftp.gnu.org/gnu/unifont/unifont-18.0.02/). It is a Modified Version of the Font Software: a subset '
    'converted to 1 bpp tables (firmware/src/font-v1/font16_tables.inc in the Turbo-IO source). It is not GNU Unifont '
    'itself.\n\n'
    + COPYRIGHT_LINE + '\n\n'
    'GNU Unifont is dual-licensed. turbo-px16 is licensed under the SIL Open Font License, Version 1.1, and is '
    'distributed under that license only. No Reserved Font Name is declared. The license text follows, unchanged from '
    'the GNU Unifont 18.0.02 release (OFL-1.1.txt).\n\n')
INC_HEADER = (
    '/* Generated by tools/font16_tables.py; do not edit.\n'
    ' * turbo-px16, derived from GNU Unifont 18.0.02 (https://unifoundry.com/unifont/): the TMG23 notification card\'s\n'
    ' * 16 px font.\n'
    ' * ' + COPYRIGHT_LINE + '\n'
    ' * This file is a Modified Version of the Font Software (a subset converted to 1 bpp tables), named turbo-px16; it is\n'
    ' * not GNU Unifont itself. It is licensed under the SIL Open Font License, Version 1.1, and distributed under that\n'
    ' * license only. The license text, with the copyright notice, is in LICENSES/unifont-OFL.txt and in tft_uni16_notice\n'
    ' * below. The license of the rest of this repository does not apply to this file.\n'
    ' */\n')
# 27 GB2312 row 1 symbols (cjk12) and 5 Latin-1 signs (lat12) that fw/tmg22 draws 12 px wide (manager's coverage check)
NARROW = '―‖‘’“”…‰※℃№←↑→↓⌒■□' \
         '▲△◆◇○◎●♀♂©®¼½¾'
OTHER_LICENSE = re.compile(r'\bGPL|General Public|public domain|\bMIT\b|Unlicense|\bCC0\b|\bBSD\b|Apache', re.I)
NOT_OUR_NAME = re.compile(r'Unifont 16\b')
# tmg23n(4b): this test's own copies of the owner's additions (2026-12-06; decomp u16/glyphs4b CHECK-4B.md, RULE-CONFIRMED.md
# and EXCEPTIONS-CONFIRMED.md)
SYMBOLS_4B = '–•€™①②③④⑤⑥⑦⑧⑨⑩♥⚠✓￥'
NARROW_4B = '–•€™♥✓'   # 8 px cells in Unifont
NAMED_4B = '嗯呃噢喔咦嘞呗嗨嘍喽嗷噗啧哒呦嗒咚嗖欸诶唔咔啾喵'   # EXCEPTIONS-CONFIRMED.md's table order
NAMED_4B_SHA256 = '7c4cab1cb63eaf405e4c951467be3c9769a2ba425773eb76a765bbb5c6cca92b'   # its 'U+XXXX' lines, sorted
NAMED_REASON = 'chat interjection, owner-approved exception'
BLOCKS_4B = (('gb2312-level1', 380), ('symbols', 18), ('named-exceptions', 24),
             ('latin-ext-a', 128), ('greek', 135), ('cyrillic', 249), ('ipa', 174))   # fonts(2): the last four
SCRIPTS_F2 = {'latin-ext-a': (0x0100, 0x017F), 'greek': (0x0370, 0x03FF), 'cyrillic': (0x0400, 0x04FF),
              'ipa': (0x0250, 0x02FF)}   # this test's own copy (fonts(2)): one range each, IPA Extensions + modifiers
MARKS = ((0x0301, 'Mn'), (0x20DD, 'Me'), (0x0600, 'Cf'))   # combining acute, enclosing circle, Arabic number sign
TARBALL_SOURCES = ('font/plane00/plane00-unassigned.hex', 'font/plane00/pua.hex', 'font/plane00/plane00-nonprinting.hex')
failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
    return cond


def sha(data):
    return hashlib.sha256(data).hexdigest()


def refuses(fn, *args):
    try:
        fn(*args)
    except SystemExit:
        return True
    return False


def git_show(path):
    r = subprocess.run(['git', '-C', FW, 'show', '%s:%s' % (TMG22_COMMIT, path)], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None


def tag_pin_check():
    """R1 baseline pin: a local fw/tmg22 tag, when present, must resolve to TMG22_COMMIT."""
    r = subprocess.run(['git', '-C', FW, 'rev-parse', '--verify', '-q', TMG22_TAG + '^{commit}'], capture_output=True, text=True)
    if r.returncode == 0:
        check(r.stdout.strip() == TMG22_COMMIT, '%s resolves to %s, not the pinned %s' % (TMG22_TAG, r.stdout.strip(), TMG22_COMMIT))


def full_digest(table):
    rec = (table['glyph'], table['bitmap'].hex(), [tuple(c) for c in table['cmaps']], table['metrics'])
    return hashlib.sha256(repr(rec).encode()).hexdigest()


def c_block(text, name):
    m = re.search(r'\n/\* %s: .*?static const TFTFont tft_%s_font[^\n]*\n' % (name, name), text, re.S)
    return m.group(0) if m else None


def c_function(text, name):
    m = re.search(r'^[^\n;]*\b%s\([^\n;]*\)\s*\{\n.*?^\}\n' % re.escape(name), text, re.S | re.M)
    return m.group(0) if m else None


def bdf_copyright(bdf):
    """This test's own reader: the COPYRIGHT property (quotes removed) from the BDF's header lines."""
    for line in bdf.split(b'\n'):
        if line.startswith(b'STARTCHAR'):
            return None
        m = re.match(rb'COPYRIGHT "(.*)"\s*$', line)
        if m:
            return m.group(1).decode('utf-8')
    return None


def base_list():
    out = []
    for line in open(LIST, encoding='ascii').read().splitlines():
        if line and not line.startswith('#'):
            check(re.fullmatch(r'U\+[0-9A-F]{4}', line) is not None, 'font16_codepoints.txt: bad line %r' % line)
            out.append(int(line[2:], 16))
    return out


def addition_blocks():
    """This test's own reader of tools/font16_additions.txt: [(block name, [code points], [line text])]."""
    blocks = []
    if not check(os.path.exists(ADDITIONS), 'A: tools/font16_additions.txt is missing'):
        return blocks
    for line in open(ADDITIONS, encoding='ascii').read().splitlines():
        if not line or line.startswith('#'):
            continue
        m = re.fullmatch(r'\[([a-z0-9-]+)\]', line)
        if m:
            blocks.append((m.group(1), [], []))
        elif check(blocks and re.fullmatch(r'U\+[0-9A-F]{4}( .*)?', line) is not None, 'font16_additions.txt: bad line %r' % line):
            blocks[-1][1].append(int(line[2:6], 16))
            blocks[-1][2].append(line)
    return blocks


def explicit_list():
    """The selected code points: the base list and every additions block, sorted."""
    out = base_list()
    for _, codes, _ in addition_blocks():
        out += codes
    check(len(out) == len(set(out)), 'the explicit lists overlap')
    return sorted(set(out))


def level1_gb18030():
    """GB2312 level 1 (rows 16-55, B0A1..D7F9) by the gb18030 codec (the generator uses gb2312)."""
    out = [ord(bytes([hi, lo]).decode('gb18030')) for hi in range(0xB0, 0xD8) for lo in range(0xA1, 0xFF)
           if (hi, lo) <= (0xD7, 0xF9)]
    check(len(out) == len(set(out)) == 3755 and all(0x4E00 <= c <= 0x9FFF for c in out), 'GB2312 level 1: %d' % len(out))
    return set(out)


def notice_bytes(text):
    m = re.search(r'static const char tft_uni16_notice\[\] =\n(.*?);\n', text, re.S)
    if not m:
        return None
    lit = ''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
    raw = re.sub(r'\\([0-7]{3}|.)', lambda x: chr(int(x.group(1), 8)) if len(x.group(1)) == 3 else x.group(1), lit)
    return raw.encode('latin-1')


def table_check(bdf, glyphs):
    gen = subprocess.run([sys.executable, '-I', os.path.join(FW, 'tools', 'font16_tables.py'), '--check'],
                         capture_output=True, text=True)
    check(gen.returncode == 0 and 'FONT16_TABLES_OK' in gen.stdout, 'font16_tables.py --check: ' + (gen.stdout + gen.stderr).strip())
    text = open(INC16, encoding='utf-8').read()
    tables = T.parse_inc(text)
    if not check(sorted(tables) == ['uni16'], 'font16_tables.inc tables: %s' % sorted(tables)):
        return 0, None, None
    t = tables['uni16']
    want = set(explicit_list())
    check(len(want) == 4980, 'code point list: %d' % len(want))
    check(t['metrics'] == (18, 3, -2, 1) and t['metrics'][0] >= 17, 'uni16 metrics %s (line pitch must be 17 or more)' % (t['metrics'],))
    check(t['glyph'][:2] == [0, 0], 'uni16: glyph id 0 is not reserved')
    prev_end = -1
    for kind, start, length, gid, offsets in t['cmaps']:
        check(start > prev_end and 0 < length < 0x10000, 'uni16: cmap U+%04X overlaps or is out of range' % start)
        if offsets is not None:
            check(offsets == sorted(set(offsets)) and offsets[0] == 0 and offsets[-1] == length - 1,
                  'uni16: cmap U+%04X list is not sorted or does not span its range' % start)
        prev_end = start + length - 1
    found, n, adv_of = set(), 0, {}
    for cp in range(0x10000):
        gid = T.glyph_id(t['cmaps'], cp)
        if gid:
            found.add(cp)
            adv, pixels = T.decode(t, gid)
            adv_of[cp] = adv
            want_adv, want_pixels = T.bdf_pixels(glyphs[cp], 1)
            check(adv == want_adv, 'uni16 U+%04X advance %d, font %d' % (cp, adv, want_adv))
            check(pixels == want_pixels, 'uni16 U+%04X pixels differ from the font' % cp)
            check(all(-2 <= y <= 13 and 0 <= x < want_adv // 16 for x, y in pixels), 'uni16 U+%04X ink leaves its cell' % cp)
            n += 1
    check(found == want, 'uni16: %d code points found, %d listed (extra %s, missing %s)' % (
        len(found), len(want), sorted(found - want)[:5], sorted(want - found)[:5]))
    check(len(t['glyph']) == 2 * (len(want) + 1), 'uni16: glyph_dsc has %d entries' % (len(t['glyph']) // 2))
    t['found'] = found
    t['adv8'] = {cp for cp, a in adv_of.items() if a == 8 * 16}   # fonts(2) A4
    # O6: the 32 narrow symbols are in the table at 8 px (advance in 1/16 px)
    check(len(NARROW) == 32 and all(adv_of.get(ord(c)) == 8 * 16 for c in NARROW),
          'O6: the 32 symbols are not all in turbo-px16 at advance 8: %s' % [
              '%s %s' % (c, adv_of.get(ord(c))) for c in NARROW if adv_of.get(ord(c)) != 128])
    # O6b (tmg23n(4b)): the added symbols keep Unifont's widths: the 8 px ones at advance 8, the others at 16
    wrong = ['%s %s' % (c, adv_of.get(ord(c))) for c in SYMBOLS_4B
             if adv_of.get(ord(c)) != (8 if c in NARROW_4B else 16) * 16]
    check(len(SYMBOLS_4B) == 18 and len(NARROW_4B) == 6 and not wrong, 'O6b: added symbols at the wrong advance: %s' % wrong)
    check('__attribute__((used))' in text, 'the notice is not kept in the image')
    check(not re.search(r'0x[0-9a-fA-F]{5,}', text), 'font16_tables.inc has a hex token of 5+ digits (rebase tools read them as addresses)')
    return n, text, t


def license_check(bdf, text):
    """O2 and O3: the exact .inc header, the composed license file, the in-image notice."""
    prop = bdf_copyright(bdf)
    check(prop is not None and prop.split(' License:', 1)[0] == COPYRIGHT_LINE,
          'O3: the BDF COPYRIGHT property does not start with this test\'s copyright line: %r' % (prop,))
    check(text.startswith(INC_HEADER), 'O2: font16_tables.inc does not start with the expected header')
    check('tft_uni16_notice' in text and 'font_tables.inc' not in text.split('*/', 1)[0],
          'O2: the Unifont table is not in its own file with its own header')
    check('turbo-px16' not in open(INC, encoding='ascii').read(), 'O2: font_tables.inc (the Fusion file) names turbo-px16')
    lic = open(LIC, 'rb').read()
    head = LICENSE_HEADER.encode('utf-8')
    check(lic.startswith(head), 'O3: LICENSES/unifont-OFL.txt does not start with the expected header')
    body = lic[len(head):]
    check(sha(body) == OFL_SHA256, 'O3: LICENSES/unifont-OFL.txt: the text after the header is not the pinned OFL 1.1 (sha256 %s)' % sha(body))
    check(body.startswith(b'The SIL Open Font License version 1.1 is copied below'), 'O3: the OFL body does not start as the release\'s text')
    check(COPYRIGHT_LINE.encode('utf-8') in head and b'\xc3\x86lla' in head and b'et al.' in head,
          'O3: the copyright notice is not verbatim (UTF-8, et al.)')
    check(notice_bytes(text) == lic, 'O4: tft_uni16_notice is not the license file\'s bytes')


def wording_check():
    """O1: OFL only, and the table is never presented as GNU Unifont itself or under another name of Unifont's."""
    texts = {}
    for rel in ('firmware/src/font-v1/font16_tables.inc', 'firmware/src/font-v1/LICENSES/unifont-OFL.txt',
                'firmware/tools/font16_tables.py', 'firmware/tools/font16_codepoints.txt', 'firmware/tools/font16_additions.txt'):
        if check(os.path.exists(os.path.join(REPO, rel)), 'O1: %s is missing' % rel):
            texts[rel] = open(os.path.join(REPO, rel), encoding='utf-8').read()
    readme = open(os.path.join(FW, 'README.md'), encoding='utf-8').read()
    m = re.search(r'\n### The notification card at 16 px.*?(?=\n### |\Z)', readme, re.S)
    if check(m is not None, 'O1: firmware/README.md has no "The notification card at 16 px" section'):
        texts['firmware/README.md (card section)'] = m.group(0)
    notices = open(os.path.join(REPO, 'THIRD_PARTY_NOTICES.md'), encoding='utf-8').read()
    m = re.search(r'\n### [^\n]*turbo-px16.*?(?=\n##|\Z)', notices, re.S)
    if m:   # the docs commit's entry (absent before it)
        texts['THIRD_PARTY_NOTICES.md (turbo-px16)'] = m.group(0)
    for rel in ('README.md', 'README-zh.md'):
        for line in open(os.path.join(REPO, rel), encoding='utf-8').read().splitlines():
            if 'Unifont' in line:
                for s in re.split(r'(?<=[.。])\s*', line):
                    if 'Unifont' in s:
                        texts.setdefault(rel + ' (Unifont sentence)', '')
                        texts[rel + ' (Unifont sentence)'] += s + '\n'
    for name, t in texts.items():
        hit = OTHER_LICENSE.search(t)
        check(hit is None, 'O1: %s names another license: %r' % (name, hit and t[max(0, hit.start() - 40):hit.end() + 20]))
        for s in re.split(r'(?<=[.。])\s+', t):
            check('PolyForm' not in s or 'does not apply' in s, 'O1: %s labels the table PolyForm: %r' % (name, s[:120]))
    for dirpath, _, names in os.walk(FW):
        for n in names:
            if n.endswith(('.c', '.h', '.inc', '.S', '.md', '.py', '.txt')) and n != os.path.basename(__file__):
                p = os.path.join(dirpath, n)
                t = open(p, encoding='utf-8', errors='replace').read()
                check(not NOT_OUR_NAME.search(t), 'O1: %s calls the card font "Unifont 16"' % os.path.relpath(p, REPO))
    for rel in ('THIRD_PARTY_NOTICES.md', 'README.md', 'README-zh.md'):
        check(not NOT_OUR_NAME.search(open(os.path.join(REPO, rel), encoding='utf-8').read()), 'O1: %s says "Unifont 16"' % rel)
    return len(texts)


def failclosed_check(base):
    """O4: altered copies of each input stop the generator."""
    d = os.path.join(base, U.FONT_DIR)
    tmp = tempfile.mkdtemp(prefix='font16-failclosed-')
    try:
        fd = os.path.join(tmp, U.FONT_DIR)
        os.makedirs(fd)
        os.symlink(os.path.join(base, G.FONT_DIR), os.path.join(tmp, G.FONT_DIR))
        names = (U.GZ_NAME, U.OFL_NAME, U.TAR_NAME)

        def setup(changed=None, data=None):
            for nm in names:
                p = os.path.join(fd, nm)
                if os.path.lexists(p):
                    os.remove(p)
                if nm == changed:
                    open(p, 'wb').write(data)
                else:
                    os.symlink(os.path.join(d, nm), p)
        setup()
        check(not refuses(U.load_inputs, tmp), 'O4: the generator refuses the unaltered inputs')
        gz = open(os.path.join(d, U.GZ_NAME), 'rb').read()
        bdf = gzip.decompress(gz)
        ofl = open(os.path.join(d, U.OFL_NAME), 'rb').read()
        prop = bdf_copyright(bdf)
        bad_bdf = bdf.replace(('COPYRIGHT "%s"' % prop).encode('utf-8'),
                              ('COPYRIGHT "%s"' % prop.replace('Ælla', 'AElla')).encode('utf-8'), 1)
        check(bad_bdf != bdf, 'O4: could not alter the COPYRIGHT property')
        cases = {'a .bdf.gz with an altered COPYRIGHT property': (U.GZ_NAME, gzip.compress(bad_bdf, mtime=0)),
                 'an altered OFL text': (U.OFL_NAME, ofl.replace(b'Version 1.1', b'Version 1.2', 1)),
                 'an altered tarball': (U.TAR_NAME, open(os.path.join(d, U.TAR_NAME), 'rb').read() + b'\0')}
        for what, (nm, data) in cases.items():
            setup(nm, data)
            check(refuses(U.load_inputs, tmp), 'O4: the generator accepts %s' % what)
        # an OFL text that passes a (moved) pin but is not the tarball's: the member comparison stops it
        alt = ofl + b'\n'
        setup(U.OFL_NAME, alt)
        saved = U.OFL_SHA256
        U.OFL_SHA256 = sha(alt)
        try:
            check(refuses(U.load_inputs, tmp), 'O4: the generator accepts an OFL text that is not the tarball\'s')
        finally:
            U.OFL_SHA256 = saved
        # the COPYRIGHT property: pinned in full, and its copyright part must be the expected line
        check(not refuses(U.check_copyright, prop), 'O4: check_copyright refuses the real property')
        for what, p in (('the AE spelling', prop.replace('Ælla', 'AElla')), ('no "et al."', prop.replace(' et al.', '')),
                        ('another license clause', prop.split(' License:')[0] + ' License: SIL Open Font License version 1.1.'),
                        ('no property', None)):
            check(refuses(U.check_copyright, p), 'O4: check_copyright accepts %s' % what)
        alt = prop.replace(' et al.', ', Someone Else, et al.')
        saved = U.COPYRIGHT_PROPERTY_SHA256
        U.COPYRIGHT_PROPERTY_SHA256 = sha(alt.encode('utf-8'))
        try:
            check(refuses(U.check_copyright, alt), 'O4: check_copyright accepts a changed copyright line under a moved pin')
        finally:
            U.COPYRIGHT_PROPERTY_SHA256 = saved
        # the code point list is pinned
        lst = os.path.join(tmp, 'list.txt')
        lines = open(LIST, encoding='ascii').read().splitlines(True)
        open(lst, 'w', encoding='ascii').write(''.join(lines[:-1]))   # still sorted and well formed: only the pin stops it
        check(refuses(U.read_codepoints, lst), 'O4: read_codepoints accepts a list that is not the pinned one')
        check(not refuses(U.read_codepoints, LIST), 'O4: read_codepoints refuses the committed list')
        # tmg23n(4b): the additions list is pinned, and each block is checked against its rule
        if not check(os.path.exists(ADDITIONS) and hasattr(U, 'read_additions') and hasattr(U, 'check_additions'),
                     'O4: no additions list, or the generator has no additions reader and check'):
            return
        add = os.path.join(tmp, 'additions.txt')
        lines = open(ADDITIONS, encoding='ascii').read().splitlines(True)
        open(add, 'w', encoding='ascii').write(''.join(lines[:-1]))
        check(refuses(U.read_additions, add), 'O4: read_additions accepts a list that is not the pinned one')
        check(not refuses(U.read_additions, ADDITIONS), 'O4: read_additions refuses the committed list')
        noreason = ''.join(l.split(' ', 1)[0] + '\n' if l.startswith('U+') and ' ' in l else l for l in lines)
        open(add, 'w', encoding='ascii').write(noreason)
        saved = U.ADDITIONS_SHA256
        U.ADDITIONS_SHA256 = sha(noreason.encode('ascii'))
        try:
            check(refuses(U.read_additions, add), 'O4: read_additions accepts a named exception without its reason')
        finally:
            U.ADDITIONS_SHA256 = saved
        try:
            blocks, base = U.read_additions(), U.read_codepoints()
        except (SystemExit, OSError) as e:
            check(False, 'O4: the generator refuses the committed lists: %s' % e)
            return
        check(not refuses(U.check_additions, base, blocks), 'O4: check_additions refuses the committed blocks')
        d = dict(blocks)
        for what, name, codes in (('a level 1 block without one hanzi', 'gb2312-level1', d['gb2312-level1'][1:]),
                                  ('a level 1 block with a level 2 hanzi', 'gb2312-level1', sorted(d['gb2312-level1'] + [0x55EF])),
                                  ('a symbols block with another symbol', 'symbols', sorted(d['symbols'] + [0x2605])),
                                  ('a named exception from level 1', 'named-exceptions', sorted(d['named-exceptions'] + [0x54C7])),
                                  ('a named exception from the base list', 'named-exceptions', sorted(d['named-exceptions'] + [0x4E2D])),
                                  ('a cyrillic block with a combining mark', 'cyrillic', sorted(d['cyrillic'] + [0x0483])),
                                  ('an ipa block without one letter', 'ipa', d['ipa'][1:])):
            check(refuses(U.check_additions, base, [(n, codes if n == name else c) for n, c in blocks]),
                  'O4: check_additions accepts %s' % what)
    finally:
        shutil.rmtree(tmp)


def selection_check(base, glyphs):
    """O5: the explicit list holds no placeholder, and the generator refuses one."""
    tar = open(os.path.join(base, U.FONT_DIR, U.TAR_NAME), 'rb').read()
    sources = {}
    with tarfile.open(fileobj=io.BytesIO(tar), mode='r:gz') as t:
        for rel in TARBALL_SOURCES:
            for line in t.extractfile('unifont-18.0.02/' + rel).read().decode('ascii').split('\n'):
                if ':' in line:
                    sources.setdefault(int(line.split(':')[0], 16), rel)
    codes = explicit_list()

    def box(cp):   # this test's own signature of the hex-digit box, on the BDF rows
        dw, bbx, rows = glyphs[cp]
        if (dw, tuple(bbx)) != (16, (16, 16, 0, -2)):
            return False
        bits = ['{:016b}'.format(r) for r in rows]
        return (bits[0] == bits[15] == '0' * 16 and all(bits[i] == '0' + '1' * 14 + '0' for i in (1, 7, 8, 14))
                and all(b[1] == b[14] == '1' for b in bits[1:15]))
    boxes = [cp for cp in glyphs if box(cp)]
    check(len(boxes) == 1308, 'O5: %d placeholder-shaped glyphs in the BDF, 1,308 expected (the signature check is broken)' % len(boxes))
    check(len(sources) == 7799, 'O5: %d code points in the three placeholder sources, 7,799 expected' % len(sources))
    for cp in codes:
        check(cp < 0x10000 and not 0xE000 <= cp <= 0xF8FF, 'O5: U+%04X is outside plane 0 or private use' % cp)
        check(cp not in sources, 'O5: U+%04X comes from %s' % (cp, sources.get(cp)))
        check(cp in glyphs and not box(cp), 'O5: U+%04X is missing or a placeholder box' % cp)
    for cp, what in ((0x0378, 'an unassigned placeholder'), (0x200D, 'ZWJ (a dashed box)'), (0xFE0F, 'VS16'),
                     (0x200B, 'ZWSP'), (0xE000, 'a private use code point'), (0x1F600, 'an emoji outside plane 0')):
        check(refuses(U.check_selection, codes + [cp], glyphs, {c: os.path.basename(s) for c, s in sources.items()}),
              'O5: the generator accepts %s (U+%04X)' % (what, cp))
    check(refuses(U.check_selection, [0x0378], glyphs, {}), 'O5: the generator\'s signature check accepts U+0378\'s box')
    check(not refuses(U.check_selection, codes, glyphs, {c: os.path.basename(s) for c, s in sources.items()}),
          'O5: the generator refuses the committed list')
    return len(codes)


def additions_check(t):
    """A1 to A3: each additions block against this test's own copy of its rule."""
    blocks = addition_blocks()
    check([(n, len(c)) for n, c, _ in blocks] == list(BLOCKS_4B), 'A: additions blocks %s' % [(n, len(c)) for n, c, _ in blocks])
    b = {n: (c, lines) for n, c, lines in blocks}
    base, level1 = set(base_list()), level1_gb18030()
    found = t['found'] if t else set()
    # A1
    lvl, _ = b.get('gb2312-level1', ([], []))
    check(lvl == sorted(level1 - base), 'A1: the gb2312-level1 block is not the %d level 1 hanzi the base list lacks' % len(level1 - base))
    check(level1 <= found, 'A1: %d GB2312 level 1 hanzi are not in the table' % len(level1 - found))
    # A2
    sym, _ = b.get('symbols', ([], []))
    check(sym == sorted(ord(c) for c in SYMBOLS_4B) and all(ord(c) in found for c in SYMBOLS_4B),
          'A2: the symbols block is not the 18 symbols, or one is not in the table')
    # A3: the named exceptions, pinned
    named, lines = b.get('named-exceptions', ([], []))
    check(len(NAMED_4B) == 24 and named == sorted(ord(c) for c in NAMED_4B),
          'A3: the named-exceptions block %s is not the owner\'s 24' % ['U+%04X' % c for c in named])
    check(sha(''.join('U+%04X\n' % c for c in named).encode('ascii')) == NAMED_4B_SHA256, 'A3: the named block is not the pinned one')
    check(len(lines) == 24 and all(l == 'U+%04X %s' % (c, NAMED_REASON) for c, l in zip(named, lines)),
          'A3: a named exception line does not carry its reason')
    check(not set(named) & (level1 | base), 'A3: a named exception is in GB2312 level 1 or the base list')
    check(all(ord(c) in found for c in NAMED_4B) and 0x55EF in found, 'A3: a named exception is not in the table')
    # A4 (fonts(2)): the four script blocks, by this test's own rule, all in the table at advance 8
    adv8 = t['adv8'] if t else set()
    for name, (lo, hi) in SCRIPTS_F2.items():
        got, _ = b.get(name, ([], []))
        rule = [c for c in range(lo, hi + 1)
                if unicodedata.category(chr(c)) not in ('Cn', 'Mn', 'Me', 'Cf') and c not in base]
        check(got == rule, 'A4: the %s block is not the rule\'s %d code points' % (name, len(rule)))
        check(set(got) <= found and set(got) <= adv8, 'A4: a %s code point is not in the table at advance 8' % name)
    for n, c, _ in blocks:
        check(c == sorted(set(c)) and not set(c) & base, 'A: block %s is not sorted and unique, or overlaps the base list' % n)
    return {n: len(c) for n, c, _ in blocks}


def limits_check(t):
    """G1: the committed table fits stock's fmt_txt fields, and the generator's guard refuses a table that does not."""
    if not check(t is not None, 'G1: no uni16 table'):
        return None
    ncm, top = len(t['cmaps']), max(gid for _, _, _, gid, _ in t['cmaps'])
    check(ncm < 512 and ncm == 20, 'G1: uni16 has %d cmaps (stock holds at most 511; 20 expected)' % ncm)
    check(top < 65536 and top == 4978, 'G1: largest glyph_id_start %d (a u16; 4,978 expected)' % top)
    guard = getattr(U, 'check_limits', None)
    if not check(guard is not None, 'G1: the generator has no check_limits guard'):
        return ncm, top
    run = lambda n, gid: [(i * 2, 1, gid if i == n - 1 else i + 1, None, 0) for i in range(n)]
    check(refuses(guard, run(512, 512)), 'G1: the generator accepts 512 cmaps')
    check(refuses(guard, run(3, 65536)), 'G1: the generator accepts a glyph_id_start of 65,536')
    check(not refuses(guard, run(511, 511)) and not refuses(guard, run(3, 65535)), 'G1: the generator refuses a table at the limits')
    return ncm, top


def marks_check(base, glyphs):
    """G2: no combining or format mark is selected, and the generator refuses one that passes every other rule."""
    codes = explicit_list()
    bad = ['U+%04X %s' % (c, unicodedata.category(chr(c))) for c in codes if unicodedata.category(chr(c)) in ('Mn', 'Me', 'Cf')]
    check(not bad, 'G2: selected combining or format marks: %s' % bad[:8])
    tar = open(os.path.join(base, U.FONT_DIR, U.TAR_NAME), 'rb').read()
    excluded = {}
    with tarfile.open(fileobj=io.BytesIO(tar), mode='r:gz') as tf:
        for rel in TARBALL_SOURCES:
            for line in tf.extractfile('unifont-18.0.02/' + rel).read().decode('ascii').split('\n'):
                if ':' in line:
                    excluded.setdefault(int(line.split(':')[0], 16), os.path.basename(rel))
    for cp, cat in MARKS:
        # it passes every other rule: in the BDF, an 8x16 or 16x16 cell, not a placeholder source, plane 0, not private use
        other_ok = (cp in glyphs and (glyphs[cp][0], tuple(glyphs[cp][1])) in ((8, (8, 16, 0, -2)), (16, (16, 16, 0, -2)))
                    and cp not in excluded and not U.is_placeholder(glyphs[cp]))
        check(other_ok and unicodedata.category(chr(cp)) == cat, 'G2: U+%04X is not a %s that passes the other rules' % (cp, cat))
        check(refuses(U.check_selection, codes + [cp], glyphs, excluded), 'G2: the generator accepts %s U+%04X' % (cat, cp))
    check(not refuses(U.check_selection, codes, glyphs, excluded), 'G2: the generator refuses the committed lists')
    return len(MARKS)


def tmg22_check():
    """R1: the default-chain tables equal fw/tmg22's. Returns {name: digest}. Also O6: the 32 were 12 px wide there."""
    tag_pin_check()
    old_text = git_show(TMG22_INC)
    if not check(old_text is not None and 'tft_lat24_font' in old_text,
                 'git show %s:%s failed (the tag is needed to check R1)' % (TMG22_TAG, TMG22_INC)):
        return {}
    text = open(INC, encoding='ascii').read()
    cur, old = T.parse_inc(text), T.parse_inc(old_text)
    out = {}
    for name in CHAIN:
        a, b = c_block(text, name), c_block(old_text, name)
        check(a is not None and a == b, '%s: the C text differs from %s' % (name, TMG22_TAG))
        if check(name in cur and name in old, '%s: table missing' % name):
            d = full_digest(cur[name])
            check(d == full_digest(old[name]), '%s: digest %s differs from %s\'s' % (name, d, TMG22_TAG))
            out[name] = d
    if 'lat12' in old and 'cjk12' in old:
        wide = []   # the first 27 in cjk12, the last 5 in lat12 (the quotes and the ellipsis are 6 px in lat12)
        for k, c in enumerate(NARROW):
            name = 'cjk12' if k < 27 else 'lat12'
            gid = T.glyph_id(old[name]['cmaps'], ord(c))
            wide.append(bool(gid) and T.decode(old[name], gid)[0] == 12 * 16)
        check(len(wide) == 32 and all(wide), 'O6: the 32 symbols are not all 12 px wide in fw/tmg22\'s tables')
    return out


def source_check():
    """R1: the boot path is fw/tmg22's text; the card font's names live only where they should."""
    old = git_show(TMG22_FONT_TEST)
    if check(old is not None, 'git show %s:%s failed' % (TMG22_TAG, TMG22_FONT_TEST)):
        cur = open(os.path.join(SRC, 'font-v1', 'font_test.c'), encoding='utf-8').read()
        for fn in BOOT_PATH:
            a, b = c_function(cur, fn), c_function(old, fn)
            check(a is not None and a == b, 'font_test.c %s differs from %s (the boot path must stay TMG22\'s)' % (fn, TMG22_TAG))
        for fn, want in T.BOOT_PATH_TEXT24.items():
            check(sha((c_function(cur, fn) or '').encode()) == want, 'font_test.c %s is not the reviewed text' % fn)
    allowed = {   # (pattern, files where it may occur)
        'a call or declaration of tft_card16_font_new': (r'\btft_card16_font_new\s*\(', {'font-v1/font_test.c', 'font-v1/font_test.h', 'notif-v1/notif_card.c'}),
        'the template tft_uni16_font': (r'\btft_uni16_font\b', {'font-v1/font_test.c', 'font-v1/font16_tables.inc'}),
        'the slot lock_card_font_slot': (r'\block_card_font_slot\b', {'lock-v1/lock_native.c', 'notif-v1/notif_card.c'}),
        'an include of font16_tables.inc': (r'#include\s+"[^"]*font16_tables\.inc"', {'font-v1/font_test.c'}),
    }
    files = 0
    for dirpath, _, names in os.walk(SRC):
        for n in names:
            if not n.endswith(('.c', '.h', '.inc', '.S')):
                continue
            path = os.path.join(dirpath, n)
            r = os.path.relpath(path, SRC).replace(os.sep, '/')
            text = open(path, encoding='utf-8', errors='replace').read()
            files += 1
            for what, (pattern, where) in allowed.items():
                if re.search(pattern, text):
                    check(r in where, '%s has %s' % (r, what))
    card = open(os.path.join(SRC, 'notif-v1', 'notif_card.c'), encoding='utf-8').read()
    body = c_function(card, 'notif_card_font') or ''
    check(card.count('tft_card16_font_new(') == 1 and 'tft_card16_font_new(' in body,
          'notif_card.c: tft_card16_font_new must be called once, inside notif_card_font')
    return files


def main():
    if not os.environ.get('TURBO_INPUTS'):
        print('FAIL font16 tables: TURBO_INPUTS is not set')
        return 1
    G.ARGS = type('A', (), {'inputs': None})()
    U.ARGS = type('A', (), {'inputs': None})()
    base = U.inputs_dir()
    bdf = gzip.decompress(open(os.path.join(base, U.FONT_DIR, U.GZ_NAME), 'rb').read())
    glyphs, _, _ = U.parse_bdf(bdf)
    n, text, table = table_check(bdf, glyphs)
    blocks = additions_check(table)
    limits = limits_check(table) or (0, 0)
    marks = marks_check(base, glyphs)
    if text is not None:
        license_check(bdf, text)
    scanned = wording_check()
    failclosed_check(base)
    listed = selection_check(base, glyphs)
    digests = tmg22_check()
    files = source_check()
    failures.extend(T.failures)   # the decoder's own parse checks
    if failures:
        print('FAIL font16 tables:\n  ' + '\n  '.join(failures[:40]) + ('\n  ...' if len(failures) > 40 else ''))
        return 1
    print('PASS font16 tables: font16_tables.inc and LICENSES/unifont-OFL.txt equal the regeneration from the pinned '
          'GNU Unifont 18.0.02 input; %d uni16 glyphs decode by fmt_txt rules to the BDF pixels and advances, found exactly '
          'for the %d listed code points; O1 OFL-only wording in %d texts; O2 the exact header; O3 license file = header '
          'with the verbatim copyright notice + the pinned OFL text, and the in-image notice is the same bytes; O4 the '
          'generator stops on each altered input; O5 no listed glyph is a placeholder and the generator refuses six kinds; '
          'O6 the 32 narrow symbols at 8 px (12 px in fw/tmg22); A1-A4 the additions blocks %s (all 3,755 GB2312 level 1 '
          'hanzi, the 18 symbols with O6b advances, the 24 pinned named exceptions, the four script blocks at 8 px); G1 %d cmaps, largest glyph_id_start %d, '
          'the guard refuses 512 cmaps and 65,536; G2 no Mn/Me/Cf selected, %d refused; R1: %s equal %s (C text and '
          'digest: %s); the boot path has %s\'s text and text24\'s; the card font names checked in %d source files' % (
              n, listed, scanned, blocks, limits[0], limits[1], marks, ', '.join(CHAIN), TMG22_TAG,
              ', '.join('%s %s' % (k, v[:12]) for k, v in digests.items()), TMG22_TAG, files))
    return 0


if __name__ == '__main__':
    sys.exit(main())
