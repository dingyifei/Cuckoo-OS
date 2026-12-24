#!/usr/bin/env python3
"""Generate src/font-v1/font_tables.inc: the font test's 1 bpp LVGL fmt_txt tables, from Fusion Pixel 12px Mono.

Font test 1 (TMG21, a private experiment) draws the 20 px and 24 px default-chain text from three chained tables per size,
Latin first, then CJK, then the extended scripts, ahead of stock Roboto (src/font-v1/font_test.c). This tool writes the chained tables
(12 px; the 24 px fonts use the same three, doubled when they are drawn), the clock tables, the board's 24 px and 48 px icon tables, their lv_font_t templates and the in-image notice, copies the font's licence
texts next to them, and writes src/board-emu-v2/tb_icons.h (the icon and mark code points). Host only; standard library
only; never connects to a device.

Inputs, under $TURBO_INPUTS/fonts/fusion-pixel-12px-v2026.11.10/, each pinned below by SHA-256:
  fusion-pixel-font-12px-monospaced-bdf-v2026.11.10.zip  the upstream release zip (github.com/TakWolf/fusion-pixel-font,
                                                          release 2026.11.10); its latin and zh_hans BDF files and its
                                                          four licence texts are pinned too
  list3500_elephantnose.txt                              the 3,500 common hanzi of the 1988 list (github.com/elephantnose/
                                                          characters), used only to choose which glyphs go in
and in the tree, pinned by SHA-256 below (ICONS_SHA256):
  assets/fonts/pixel-icons.txt                           the TurboIO pixel icon set, draft 3 (original drawings, a
                                                          verbatim copy of the board design's file); its 46 icons of
                                                          12x12 go in, in file order, and six of its marks (MARKS);
                                                          not the other marks or the 16x16 samples
  assets/fonts/clock-digits.txt                          the clock's plain zero (CLOCK_DIGITS_SHA256; original drawing,
                                                          a verbatim copy of the board design's file): glyph
                                                          zero-plain, 5x8
  assets/fonts/clock-tables.txt                          the segment and dot-matrix clock digits (CLOCK_TABLES_SHA256;
                                                          original drawings, a verbatim copy of the board design's file)
  assets/fonts/pixel-signs.txt                           characters that neither BDF file draws (PIXEL_SIGNS_SHA256;
                                                          original drawings, each a whole cell of 6x12 or 12x12)

Tables:
  lat12  from the latin file: ASCII 0x20..0x7E, Latin-1 0xA0..0xFF (the font has no U+00AD) and the eight General
         Punctuation forms the latin file draws 6 px wide: U+2018 2019 201C 201D 2024 2025 2026 2027 (U+00B7 is in
         Latin-1). 198 Latin glyphs, 4 cmaps. TMG23 (R1): lat12 and cjk12 are byte for byte fw/tmg22's
         (tests/font_tables_test.py compares them with the tag's file); the board's icons and marks are in tbi24 only.
  cjk12  from the zh_hans file: the target set of survey 05 = the 3,500 list, ASCII, ASCII punctuation, GB2312 row 1
         (the gb2312 codec at A1A1..A1FE) and U+FF01..FF5E: 3,781 code points, of which the font has 3,750. Code points
         it lacks are left out and fall through to the stock chain.
  lat24, cjk24  no tables, only the lv_font_t templates of the 24 px fonts (line height 24, base 4) over lat12 and
         cjk12: font_test.c doubles box, offsets, advance and pixels when it draws. Through TMG26 both were stored
         tables, the same glyphs doubled (expanded(t, 2)); --stored24 still writes those, as the tests' reference.
  clk72  the lat12 glyphs '0'..'9' and ':' expanded six times (expanded(t, 6)): each pixel a 6x6 block; box, offsets
         and advance x6; line height 72, base 12. Digit box 30x48, colon box 6x36 (ofs_x 12), advance 36. With
         CLOCK_PLAIN_ZERO (default, for clock digits only), its '0' is clock-digits.txt's
         zero-plain in the font zero's box, offsets and advance, not the font's marked zero; the text tables keep the
         font's zero. It is in no font chain: a module builds a font object from tft_clk72_font at run time. Its
         lv_font_t template is marked unused, so a translation unit that includes the tables without the clock still
         compiles.
  ico48  the 46 icons expanded four times (expanded(t, 4)): 48x48 px cells, advance 48, line height 48, base 8, kept as
         their tight ink box; the same code points as in tbi24. No font chain; the board's edge stop builds a font
         object from tft_ico48_font at run time (tft_icon48_font_new). Template marked unused, as clk72's.
  clk24, clk48, clk96  (EMU-only clocks) the same eleven glyphs as clk72 expanded 2, 4 and 8 times.
         With CLOCK_PLAIN_ZERO their '0' is the plain zero too: every pixel clock table (PLAIN_ZERO_SCALES: 2, 4, 6, 8)
         follows the one switch, so the pixel clock has the same zero at every size. Digit boxes 10x16, 20x32, 40x64.
         Appended after ico48, so the tables before them stay byte for byte.
  seg34, seg51, seg68, dot28, dot49, dot63  the segment and dot-matrix clock digits of
         assets/fonts/clock-tables.txt at sizes M, L and XL (the number is the digit height): '0'..'9' and ':', each
         drawn in a fixed box whose bottom row sits on the baseline, kept as its tight ink box; advance as the file
         gives it; line height = the box height, base line 0. TurboIO's own drawings, not font glyphs (their zero is
         drawn plain and does not follow CLOCK_PLAIN_ZERO).
  tbi24  (TMG23, R1) the board's 24 px icons and marks, in no font chain: the 46 icons as U+E000..U+E02D (the i-th 12x12
         icon of the file is U+E000 + i), each doubled into a 24x24 px cell, advance 24 (at 1x: placed in the hanzi cell,
         grid row 0 at 9 px above the baseline, row 11 at 2 px below, kept as their tight ink box), then the marks
         (MARKS order) as U+E02E..U+E033, each doubled with its own box (chev 6x10, edge 16x32, chev-up 10x6, layer-bar
         12x6) and its width as advance, its top row at the top of the line (1x: BBX w h 0 10-h). Line height 24, base 4,
         as lat24, so a board label keeps lat24's line box. The board builds a font object from tft_tbi24_font only after
         its guard armed it (tft_icon24_font_new). They are not in
         lat12 or lat24, which every boot installs in the 20 px and 24 px default chains. Appended last, so the tables before it stay byte for byte.
  ext12  the scripts beyond Latin-1 that the latin file draws: every code point of Latin Extended-A U+0100..017F,
         Latin Extended-B U+0180..024F, Greek and Coptic U+0370..03FF and Cyrillic U+0400..04FF that the file has
         (EXT_BLOCKS; 126 + 115 + 99 + 151 = 491 glyphs, all 6 px cells, as lat12's). The file has no IPA letter. Then
         from the zh_hans file, in its 6 and 12 px cells, 34 hanzi and 43 signs by name (EXT_HANZI, EXT_SIGNS, EXT_SAME)
         and the 375 hanzi of GB2312 level 1 (rows 16-55, 3,755 hanzi) that neither the 3,500 list nor EXT_HANZI has, such as the
         surnames U+4FDE and U+502A: with them the 12 px tables hold every hanzi that turbo-px16 holds. Then
         the 15 signs of pixel-signs.txt, which that file lacks (EXT_DRAWN). Third in the default chains, after cjk12. Appended last, so the tables before it stay byte for byte.
  ext24  no table, only the 24 px font's template over ext12, as lat24 and cjk24; --stored24 writes its stored form too.
The general expand is expanded(t, n): each pixel an n x n block; box, offsets and advance x n; line height 12n and
base 2n. n = 2 gives the earlier doubling byte for byte (tests/font_tables_test.py keeps digests of the lat24 and
cjk24 records made before it).

Format (stock 1.0.6.11 LVGL fmt_txt; src/font-v1/font_abi.h asserts the layout against src/stock_layout.h names and,
for the fields one stock function reads, its own TFT_ABI_* constants): bpp 1, plain bitmaps (bitmap_format 0), no
kerning. Each glyph's bitmap is its tight ink box, rows top to bottom, bits MSB first and continuing across rows, padded
to a byte at the glyph's end; an inkless glyph (space) has a 0x0 box.
glyph_dsc entry 0 is reserved (all zero); glyph ids follow code point order from 1. A glyph_dsc entry is two words:
bitmap_index | adv_w << 20 (adv_w in 1/16 px), then box_w | box_h << 8 | ofs_x << 16 | ofs_y << 24 (ofs_y = the ink
box's bottom row above the baseline, as BDF BBX y). Bitmaps are emitted as little-endian words, so the bytes are in order;
32-bit words are written in decimal (see emit_words).
Cmaps: code points in sorted runs; a run of RUN_MIN or more consecutive code points is a FORMAT0_TINY cmap, and the code
points between runs form SPARSE_TINY cmaps (u16 offsets from range_start, ascending) whose ranges never reach into a
neighbour's, because stock's lookup answers from the first cmap whose range holds the code point.

usage: font_tables.py [--inputs DIR] [--out INC] [--licenses DIR] [--icons-h H] [--check] [--sizes] [--stored24 FILE]
  --check   write nothing; exit 1 unless the .inc, tb_icons.h and the licence copies equal the regeneration byte for byte
  --sizes   print each table's byte counts
  --stored24 FILE   write only the stored form of lat24, cjk24 and ext24 (C text, for the tests) to FILE
"""
import argparse
import hashlib
import io
import os
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..'))
DEFAULT_OUT = os.path.join(ROOT, 'src', 'font-v1', 'font_tables.inc')
DEFAULT_LICENSES = os.path.join(ROOT, 'src', 'font-v1', 'LICENSES')
DEFAULT_ICONS_H = os.path.join(ROOT, 'src', 'board-emu-v2', 'tb_icons.h')
ICONS_PATH = os.path.join(ROOT, 'assets', 'fonts', 'pixel-icons.txt')   # in the tree, not under $TURBO_INPUTS
ICONS_SHA256 = '2b37c40ad5839c8be296fe675ce5ebb3214975c28bf914eb7deeb325e7b8b3e9'   # draft 3
ICON_GRID = 12         # only the icons of this grid go in (not the other marks, not the 16x16 samples)
ICON_COUNT = 46
ICON_BASE = 0xE000     # private use: the i-th icon in file order is U+E000 + i
MARKS = ('chev-left', 'chev-right', 'edge-left', 'edge-right', 'chev-up', 'layer-bar')   # tbi24 only, after the icons
# (U+E02E..U+E033; chev-up and layer-bar, the second layer's pager marks, come last, so the first four keep their code points)
CLOCK_CODES = tuple(range(0x30, 0x3B))   # '0'..'9' and ':'
CLOCK_SCALE = 6
CLOCK_DIGITS_PATH = os.path.join(ROOT, 'assets', 'fonts', 'clock-digits.txt')
CLOCK_DIGITS_SHA256 = '3c68081ee760e5129d42566a43db7ba886d57ecce99a5eb6a1a807cc78da87b4'
CLOCK_PLAIN_ZERO = True   # the plain zero for clock digits only (False: the font's marked zero)
# This one switch covers every pixel clock table in PLAIN_ZERO_SCALES: False gives the marked zero to all of them. The segment and dot-matrix tables keep their drawn plain zero either way.
ICON48_SCALE = 4
ICON24_SCALE = 2         # TMG23: tbi24, the board's 24 px icons and marks
CLOCK_SCALES = (2, 4, 8)                 # the pixel clock's S, M and XL tables (clk72 is L)
PLAIN_ZERO_SCALES = (2, 4, 6, 8)         # the pixel clock tables that take the plain zero when CLOCK_PLAIN_ZERO is on
CLOCK_TABLES_PATH = os.path.join(ROOT, 'assets', 'fonts', 'clock-tables.txt')
CLOCK_TABLES_SHA256 = '62b087e9a6cb4012c26736389f1b90ad8a37450b94a75bfe418cae76293a7611'
PIXEL_SIGNS_PATH = os.path.join(ROOT, 'assets', 'fonts', 'pixel-signs.txt')
PIXEL_SIGNS_SHA256 = 'f4fcfc6a57e82bfb429cecc059a94247bdfdbe765a40c4b9022c279c50a08cc2'
CLOCK_STYLES = (('segment', 'seg'), ('dots', 'dot'))   # clock-tables.txt style -> table name prefix
CLOCK_SIZES = ('M', 'L', 'XL')
FONT_DIR = os.path.join('fonts', 'fusion-pixel-12px-v2026.11.10')
ZIP_NAME = 'fusion-pixel-font-12px-monospaced-bdf-v2026.11.10.zip'
ZIP_SHA256 = 'bbf8efa39f165dee5e52ed1c2ccc21f7d7d32dd6e536190cba55065220b2c0a5'
LIST_NAME = 'list3500_elephantnose.txt'
LIST_SHA256 = '21e94a29b6c63de1e0635d5757ffa2d3097dc653261ea3b0183baeb451bad48c'
MEMBERS = {   # zip member -> sha256
    'fusion-pixel-12px-monospaced-latin.bdf': '98f4556252e3f2b7be844c0ac7428772686c734872325c7d716698b8b899378d',
    'fusion-pixel-12px-monospaced-zh_hans.bdf': 'fce624869a7ddc228b45173d8a9f9a3a7a7f3e86ad8008d23d5611218d608f08',
}
LICENSES = {  # zip member -> (file name under LICENSES/, sha256); copied verbatim
    'OFL.txt': ('fusion-pixel-OFL.txt', 'bc518cf64b8032c07690f33cc270c35c179255a6ac8efa7c165ebae7e8f76a63'),
    'LICENSES/ark-pixel/OFL.txt': ('ark-pixel-OFL.txt', '3ab41567e68e3988ba1ef16dd2644eca95ca5648ea12e7d46e6287fc0bbe5aee'),
    'LICENSES/cubic-11/OFL.txt': ('cubic-11-OFL.txt', '2b6e5938e5cffa0b9e183bd05f8c363e174e7ebed1a0556e2855fd1707fa2188'),
    'LICENSES/galmuri/LICENSE.txt': ('galmuri-LICENSE.txt', '86a3ee9495f942f0243f18c103da9faca27adb88142613edb8bb852e56c892c1'),
}
LAT_PUNCT = (0x2018, 0x2019, 0x201C, 0x201D, 0x2024, 0x2025, 0x2026, 0x2027)
EXT_BLOCKS = ((0x0100, 0x017F), (0x0180, 0x024F), (0x0370, 0x03FF), (0x0400, 0x04FF))   # ext12
EXT_COUNT = 491
# ext12 too, drawn from the zh_hans file: single characters outside the sets above that our and RayNeo's texts use (a ramp, "listening", "noisy",
# names of languages, the pet's words), the chat interjections of font16_additions.txt (the last 22) and the signs that phone texts bring. U+2014, the dash of Chinese texts, is here because the gb2312 codec
# gives U+2015 for that sign of row 1. What the file lacks is drawn in pixel-signs.txt (EXT_DRAWN).
EXT_HANZI = (0x3007, 0x5179, 0x531D, 0x549A, 0x54BB, 0x54E6, 0x5608, 0x5662, 0x631D, 0x8046,
             0x8654, 0x9640,
             0x5443, 0x5457, 0x5466, 0x5494, 0x54A6, 0x54D2, 0x5514, 0x5567, 0x557E, 0x5594, 0x55B5,
             0x55BD, 0x55D2, 0x55D6, 0x55E8, 0x55EF, 0x55F7, 0x560D, 0x561E, 0x5657, 0x6B38, 0x8BF6)
EXT_LEVEL1_COUNT = 375   # the hanzi of GB2312 level 1 that ext12 adds beyond the 3,500 list and EXT_HANZI
EXT_SIGNS = (0x1E9E, 0x2010, 0x2011, 0x2013, 0x2014, 0x201A, 0x201E, 0x2022, 0x2109, 0x2122,
             0x2153, 0x2154, 0x2194, 0x2196, 0x2197, 0x2198, 0x2199, 0x21D2) + tuple(range(0x2460, 0x246A)) + (
             0x25AA, 0x25AB, 0x25B6, 0x25BA, 0x25BC, 0x25C0, 0x25E6, 0x2661, 0x2665, 0x266A, 0x266B, 0xFFE5)
# Characters the file has only under another code point: the minus sign (its en dash is the bar of its plus sign, at the same height and
# width), the increment (its capital delta) and the summation sign (its capital sigma).
EXT_SAME = {0x2212: 0x2013, 0x2206: 0x0394, 0x2211: 0x03A3}
EXT_DRAWN = (0x2039, 0x203A, 0x20A9, 0x20AC, 0x20B9, 0x2121, 0x221A, 0x221E, 0x2248, 0x2260, 0x2264, 0x2265, 0x26A0, 0x2713, 0x2717)
RUN_MIN = 8            # consecutive code points that make a FORMAT0_TINY cmap
CMAP_FORMAT0_TINY = 2  # stock cmap type values (TFT_ABI_CMAP_* in font_abi.h; these are the generator's copies)
CMAP_SPARSE_TINY = 3
SPARSE_SPAN = 0x10000  # a SPARSE_TINY range and its u16 offsets stay below this
WORDS_PER_LINE = 8
NOTICE_FMT = ('Fusion Pixel Font 12px Mono 2026.11.10, Copyright (c) 2022, TakWolf (https://takwolf.com), '
          'licensed under the SIL Open Font License, Version 1.1; with glyphs from Ark Pixel Font '
          '(Copyright (c) 2021, TakWolf), Cubic 11 and Galmuri (Copyright (c) 2019-2025 Lee Minseo). '
          'Modified Version: subset, 1 bpp tables, doubled for 24 px, and digits and colon two, four, six and eight '
              'times for clocks%s, with 15 added TurboIO signs (U+20AC and others that the font lacks), and 46 TurboIO pixel '
              'icons at U+E000..U+E02D and 6 marks at U+E02E..U+E033 in board-only 24 px and 48 px tables. Licence texts ship with the source (firmware/src/font-v1/LICENSES). Font name in '
              'this firmware: turbo-px12.')


def notice():
    """The in-image notice; it names the redrawn clock zero only when CLOCK_PLAIN_ZERO puts it in."""
    return NOTICE_FMT % (' (with a redrawn plain zero)' if CLOCK_PLAIN_ZERO else '')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def inputs_dir(given=None):
    base = given or os.environ.get('TURBO_INPUTS')
    if not base:
        raise SystemExit('font_tables: TURBO_INPUTS is not set (or pass --inputs)')
    return os.path.join(base, FONT_DIR)


def load_inputs(directory):
    """(members {name: bytes}, licence texts {zip name: bytes}, the 3,500 list as code points), every one checked."""
    zpath = os.path.join(directory, ZIP_NAME)
    data = open(zpath, 'rb').read()
    if sha(data) != ZIP_SHA256:
        raise SystemExit('font_tables: %s is not the pinned zip' % ZIP_NAME)
    members, licences = {}, {}
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for name, want in MEMBERS.items():
            members[name] = z.read(name)
            if sha(members[name]) != want:
                raise SystemExit('font_tables: zip member %s is not the pinned file' % name)
        for name, (_, want) in LICENSES.items():
            licences[name] = z.read(name)
            if sha(licences[name]) != want:
                raise SystemExit('font_tables: zip member %s is not the pinned licence' % name)
    listed = open(os.path.join(directory, LIST_NAME), 'rb').read()
    if sha(listed) != LIST_SHA256:
        raise SystemExit('font_tables: %s is not the pinned list' % LIST_NAME)
    hanzi = [ord(c) for c in listed.decode('utf-8') if not c.isspace()]
    assert len(hanzi) == len(set(hanzi)) == 3500 and all(0x4E00 <= c <= 0x9FFF for c in hanzi), 'unexpected 3,500 list'
    return members, licences, hanzi


def read_grids(path, pin):
    """{name: (w, h, rows)} of every grid in a text-grid file (pixel-icons.txt format), the file checked against pin."""
    data = open(path, 'rb').read()
    if sha(data) != pin:
        raise SystemExit('font_tables: %s is not the pinned file' % os.path.relpath(path, ROOT))
    lines, out, i = data.decode('ascii').splitlines(), {}, 0
    while i < len(lines):
        head = lines[i].split()
        i += 1
        if not head or head[0] != 'icon':
            continue
        name, (w, h) = head[1], (int(v) for v in head[2].split('x'))
        rows = lines[i:i + h]
        i += h
        assert len(rows) == h and all(len(r) == w and set(r) <= set('.#') for r in rows), 'bad grid ' + name
        assert name not in out, 'grid named twice: ' + name
        out[name] = (w, h, [int(r.replace('#', '1').replace('.', '0'), 2) for r in rows])
    return out


def load_marks(path=ICONS_PATH):
    """[(name, glyph)] of MARKS, each in parse_bdf's form with its top row at the top of the 12 px line: BBX w h 0 10-h
    (the line runs from 10 above the baseline to 2 below), advance w."""
    grids = read_grids(path, ICONS_SHA256)
    out = []
    for name in MARKS:
        w, h, bits = grids[name]
        assert any(bits), 'inkless mark ' + name
        out.append((name, (w, (w, h, 0, 10 - h), bits)))
    return out


def load_signs(path=PIXEL_SIGNS_PATH):
    """{code point: glyph in parse_bdf's form} of pixel-signs.txt: each grid is the whole cell, 6 or 12 px wide (its advance), rows from
    9 above the baseline to 2 below, as load_icons places its icons."""
    out = {}
    for name, (w, h, bits) in read_grids(path, PIXEL_SIGNS_SHA256).items():
        assert name[0] == 'u' and w in (6, 12) and h == 12 and any(bits), 'bad sign ' + name
        out[int(name[1:], 16)] = (w, (w, h, 0, -2), bits)
    assert sorted(out) == list(EXT_DRAWN), 'pixel-signs.txt does not hold exactly EXT_DRAWN'
    return out


def plain_zero(lat_zero, path=CLOCK_DIGITS_PATH):
    """The clock's '0': clock-digits.txt's zero-plain (5x8) in the box, offsets and advance of the font's zero."""
    grids = read_grids(path, CLOCK_DIGITS_SHA256)
    w, h, bits = grids['zero-plain']
    adv, bw, bh, ox, oy, _ = tight(lat_zero)
    assert (w, h) == (bw, bh) == (5, 8), 'zero-plain is not the font zero\'s 5x8 box'
    glyph = (adv, (w, h, ox, oy), bits)
    assert tight(glyph)[:5] == (adv, bw, bh, ox, oy), 'zero-plain does not fill its box'
    return glyph


def load_clock_tables(path=CLOCK_TABLES_PATH):
    """{(style, size): {code point: glyph in parse_bdf's form}} from clock-tables.txt: 'glyph <style>-<size>-<char>
    <w>x<h> adv <a>' and h rows; each glyph's box stands on the baseline (BBX w h 0 0), dwidth = adv."""
    data = open(path, 'rb').read()
    if sha(data) != CLOCK_TABLES_SHA256:
        raise SystemExit('font_tables: %s is not the pinned clock tables file' % os.path.relpath(path, ROOT))
    lines = data.decode('ascii').splitlines()
    out, i = {}, 0
    while i < len(lines):
        head = lines[i].split()
        i += 1
        if not head or head[0] != 'glyph':
            continue
        style, size, ch = head[1].split('-')
        w, h = (int(v) for v in head[2].split('x'))
        assert head[3] == 'adv', 'bad glyph head ' + lines[i - 1]
        rows = lines[i:i + h]
        i += h
        assert len(rows) == h and all(len(r) == w and set(r) <= set('.#') for r in rows), 'bad glyph ' + head[1]
        cp = ord(':') if ch == 'colon' else ord(ch)
        glyphs = out.setdefault((style, size), {})
        assert cp not in glyphs, 'glyph %s twice' % head[1]
        glyphs[cp] = (int(head[4]), (w, h, 0, 0), [int(r.replace('#', '1').replace('.', '0'), 2) for r in rows])
    assert sorted(out) == sorted((st, sz) for st, _ in CLOCK_STYLES for sz in CLOCK_SIZES), sorted(out)
    for key, glyphs in out.items():
        assert sorted(glyphs) == list(CLOCK_CODES), key
        assert len({g[1][1] for g in glyphs.values()}) == 1, '%s: glyph heights differ' % (key,)
    return out


def load_icons(path=ICONS_PATH):
    """[(name, glyph)] of the 12x12 icons in file order, each glyph in parse_bdf's form: dwidth 12, BBX 12 12 0 -2
    (the 12 px font's hanzi cell: rows 0..11 top to bottom stand from 9 above the baseline to 2 below)."""
    data = open(path, 'rb').read()
    if sha(data) != ICONS_SHA256:
        raise SystemExit('font_tables: %s is not the pinned icon file' % os.path.relpath(path, ROOT))
    lines = data.decode('ascii').splitlines()
    icons, i = [], 0
    while i < len(lines):
        head = lines[i].split()
        i += 1
        if not head or head[0] != 'icon':
            continue
        name, (w, h) = head[1], (int(v) for v in head[2].split('x'))
        rows = lines[i:i + h]
        i += h
        assert len(rows) == h and all(len(r) == w and set(r) <= set('.#') for r in rows), 'bad icon ' + name
        if (w, h) != (ICON_GRID, ICON_GRID):
            continue
        bits = [int(r.replace('#', '1').replace('.', '0'), 2) for r in rows]
        assert any(bits), 'inkless icon ' + name
        icons.append((name, (ICON_GRID, (ICON_GRID, ICON_GRID, 0, -2), bits)))
    names = [n for n, _ in icons]
    assert len(icons) == ICON_COUNT and len(set(names)) == len(names), '%d icons of %dx%d' % (len(icons), ICON_GRID, ICON_GRID)
    return icons


def parse_bdf(data):
    """{code point: (dwidth, (w, h, xoff, yoff), [row ints, MSB = leftmost of w])} and the font properties."""
    glyphs, props, cur, rows = {}, {}, None, None
    for line in data.decode('ascii').splitlines():
        word = line.split(' ', 1)[0]
        if rows is not None:
            if word == 'ENDCHAR':
                w = cur['bbx'][0]
                bits = len(rows[0]) * 4 if rows else 0
                cur['rows'] = [int(r, 16) >> (bits - w) if bits else 0 for r in rows]
                if cur['enc'] >= 0:
                    glyphs[cur['enc']] = (cur['dw'], cur['bbx'], cur['rows'])
                cur, rows = None, None
            else:
                rows.append(line.strip())
        elif word == 'STARTCHAR':
            cur = {}
        elif cur is None:
            if word in ('FONT_ASCENT', 'FONT_DESCENT', 'UNDERLINE_POSITION', 'UNDERLINE_THICKNESS', 'PIXEL_SIZE'):
                props[word] = int(line.split()[1])
        elif word == 'ENCODING':
            cur['enc'] = int(line.split()[1])
        elif word == 'DWIDTH':
            cur['dw'] = int(line.split()[1])
        elif word == 'BBX':
            cur['bbx'] = tuple(int(v) for v in line.split()[1:5])
        elif word == 'BITMAP':
            rows = []
    return glyphs, props


def tight(glyph):
    """(adv_px, box_w, box_h, ofs_x, ofs_y, rows) of the ink box; rows are ints of box_w bits, MSB leftmost."""
    dw, (w, h, xoff, yoff), rows = glyph
    assert len(rows) == h
    ink = [i for i, r in enumerate(rows) if r]
    if not ink:
        return dw, 0, 0, 0, 0, []
    cols = 0
    for r in rows:
        cols |= r
    left = next(i for i in range(w) if cols >> (w - 1 - i) & 1)
    right = next(i for i in reversed(range(w)) if cols >> (w - 1 - i) & 1)
    top, bottom = ink[0], ink[-1]
    bw = right - left + 1
    box = [(rows[i] >> (w - 1 - right)) & ((1 << bw) - 1) for i in range(top, bottom + 1)]
    return dw, bw, bottom - top + 1, xoff + left, yoff + (h - 1 - bottom), box


def expanded(t, n):
    """The glyph scaled n times: each pixel an n x n block; box, offsets and advance x n (n = 1 is the glyph itself)."""
    adv, bw, bh, ox, oy, rows = t
    block = (1 << n) - 1
    out = []
    for r in rows:
        d = 0
        for i in range(bw):
            if r >> (bw - 1 - i) & 1:
                d |= block << (n * (bw - 1 - i))
        out += [d] * n
    return adv * n, bw * n, bh * n, ox * n, oy * n, out


def pack(bw, rows):
    """MSB-first bits, continuing across rows, padded to a byte at the end."""
    bits = ''.join(format(r, '0%db' % bw) for r in rows) if bw else ''
    bits += '0' * (-len(bits) % 8)
    return bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits), 8))


def cmaps_for(codes):
    """[(range_start, range_length, gid_start, offsets or None, type)] for sorted unique code points, gids from 1."""
    runs, i = [], 0
    while i < len(codes):
        j = i
        while j + 1 < len(codes) and codes[j + 1] == codes[j] + 1:
            j += 1
        runs.append(codes[i:j + 1])
        i = j + 1
    out, gid, loose = [], 1, []

    def flush():
        nonlocal gid, loose
        while loose:
            start = loose[0]
            part = [c for c in loose if c - start < SPARSE_SPAN]
            loose = loose[len(part):]
            out.append((start, part[-1] - start + 1, gid, [c - start for c in part], CMAP_SPARSE_TINY))
            gid += len(part)

    for run in runs:
        if len(run) >= RUN_MIN:
            flush()
            out.append((run[0], len(run), gid, None, CMAP_FORMAT0_TINY))
            gid += len(run)
        else:
            loose += run
    flush()
    for (s, n, _, _, _), (s2, _, _, _, _) in zip(out, out[1:]):
        assert s + n <= s2, 'cmap ranges overlap'
    assert all(0 < n < SPARSE_SPAN for _, n, _, _, _ in out)
    return out


def build_table(glyphs, codes, scale):
    """Bitmap bytes, glyph words and cmaps for `codes` (sorted, all present), each glyph expanded `scale` times."""
    bitmap, words = bytearray(), [0, 0]   # entry 0 reserved
    for c in codes:
        adv, bw, bh, ox, oy, rows = expanded(tight(glyphs[c]), scale)
        index = len(bitmap)
        bitmap += pack(bw, rows)
        assert index < 1 << 20 and 0 <= adv * 16 < 1 << 12 and 0 <= bw < 256 and 0 <= bh < 256
        assert -128 <= ox < 128 and -128 <= oy < 128
        words += [index | (adv * 16) << 20, bw | bh << 8 | (ox & 0xff) << 16 | (oy & 0xff) << 24]
    return bytes(bitmap), words, cmaps_for(codes)


def tables(chain_scales=(1,)):
    """The tables in file order. chain_scales (1, 2) adds the stored form of lat24, cjk24 and ext24 (stored24())."""
    members, licences, hanzi = load_inputs(inputs_dir(ARGS.inputs))
    lat, lat_props = parse_bdf(members['fusion-pixel-12px-monospaced-latin.bdf'])
    zh, zh_props = parse_bdf(members['fusion-pixel-12px-monospaced-zh_hans.bdf'])
    for p in (lat_props, zh_props):
        assert (p['PIXEL_SIZE'], p['FONT_ASCENT'], p['FONT_DESCENT']) == (12, 10, 2), p
    ascii_ = list(range(0x20, 0x7F))
    lat_codes = sorted(c for c in ascii_ + list(range(0xA0, 0x100)) + list(LAT_PUNCT) if c in lat)
    assert len(lat_codes) == 198 and 0xAD not in lat_codes
    row1 = {ord(bytes([0xA1, b]).decode('gb2312')) for b in range(0xA1, 0xFF)}
    punct = {c for c in ascii_ if not chr(c).isalnum() and c != 0x20}
    target = set(hanzi) | set(ascii_) | punct | row1 | set(range(0xFF01, 0xFF5F))
    assert len(target) == 3781, len(target)
    cjk_codes = sorted(c for c in target if c in zh)
    assert len(cjk_codes) == 3750, len(cjk_codes)
    # GB2312 level 1: rows 16 to 55 (the codec has no character for the last five places of row 55)
    level1 = {ord(c) for a in range(0xB0, 0xD8) for b in range(0xA1, 0xFF) for c in bytes([a, b]).decode('gb2312', 'ignore')}
    level1 = tuple(sorted(level1 - set(cjk_codes) - set(EXT_HANZI)))
    assert len(level1) == EXT_LEVEL1_COUNT, len(level1)
    icons = load_icons()
    marks = load_marks()
    icon_codes = [ICON_BASE + i for i in range(len(icons))]
    mark_codes = [ICON_BASE + len(icons) + i for i in range(len(marks))]
    assert not set(icon_codes + mark_codes) & set(lat_codes)
    lat_icons = dict(lat)   # the latin file draws some private-use code points too; none of them is in lat_codes
    lat_icons.update(zip(icon_codes, (g for _, g in icons)))
    lat_icons.update(zip(mark_codes, (g for _, g in marks)))
    clock = dict(lat)
    if CLOCK_PLAIN_ZERO:
        clock[0x30] = plain_zero(lat[0x30])
    line = lat_props['FONT_ASCENT'] + lat_props['FONT_DESCENT']
    base = lat_props['FONT_DESCENT']
    under = (lat_props['UNDERLINE_POSITION'], lat_props['UNDERLINE_THICKNESS'])
    out = []
    for name, glyphs, codes, scales in (('lat', lat, lat_codes, chain_scales), ('cjk', zh, cjk_codes, chain_scales),
                                        ('clk', clock if CLOCK_SCALE in PLAIN_ZERO_SCALES else lat, list(CLOCK_CODES),
                                         (CLOCK_SCALE,)),
                                        ('ico', lat_icons, icon_codes, (ICON48_SCALE,))):
        for scale in scales:
            out.append(dict(name='%s%d' % (name, 12 * scale), codes=codes, line=line * scale, base=base * scale,
                            under=(under[0] * scale, under[1] * scale), table=build_table(glyphs, codes, scale)))
            if name in ('lat', 'cjk') and scale == 1:
                out[-1]['twice'] = dict(name=name + '24', line=2 * line, base=2 * base, under=(2 * under[0], 2 * under[1]))
    # The clock tables, appended after ico48, so the tables before them stay byte for byte. The pixel
    # tables take the plain zero exactly as clk72 does (the `clock` glyphs follow CLOCK_PLAIN_ZERO).
    for scale in CLOCK_SCALES:
        glyphs = clock if scale in PLAIN_ZERO_SCALES else lat
        out.append(dict(name='clk%d' % (12 * scale), codes=list(CLOCK_CODES), line=line * scale, base=base * scale,
                        under=(under[0] * scale, under[1] * scale), table=build_table(glyphs, list(CLOCK_CODES), scale)))
    drawn = load_clock_tables()
    for style, prefix in CLOCK_STYLES:
        for size in CLOCK_SIZES:
            glyphs = drawn[(style, size)]
            h = glyphs[ord('0')][1][1]
            out.append(dict(name='%s%d' % (prefix, h), codes=list(CLOCK_CODES), line=h, base=0, under=(0, 0),
                            table=build_table(glyphs, list(CLOCK_CODES), 1)))
    # TMG23 (R1): the board's 24 px icons and marks, last, so every table before it stays byte for byte.
    cs, scale = icon_codes + mark_codes, ICON24_SCALE
    out.append(dict(name='tbi%d' % (12 * scale), codes=cs, line=line * scale, base=base * scale,
                    under=(under[0] * scale, under[1] * scale), table=build_table(lat_icons, cs, scale)))
    # ext12: the third default-chain table, last, so every table before it stays byte for byte.
    ext_codes = sorted(c for lo, hi in EXT_BLOCKS for c in range(lo, hi + 1) if c in lat)
    assert len(ext_codes) == EXT_COUNT, len(ext_codes)
    ext = dict(lat)
    ext.update((c, zh[c]) for c in EXT_HANZI + level1 + EXT_SIGNS)
    ext.update((c, zh[same]) for c, same in EXT_SAME.items())
    signs = load_signs()
    assert not any(c in font for c in list(EXT_SAME) + list(EXT_DRAWN) for font in (lat, zh)), 'the font draws a sign that is replaced here'
    ext.update(signs)
    ext_codes = sorted(ext_codes + list(EXT_HANZI + level1 + EXT_SIGNS) + list(EXT_SAME) + list(signs))
    assert len(set(ext_codes)) == len(ext_codes) and not set(ext_codes) & (set(lat_codes) | set(cjk_codes)), 'ext12 holds a code point twice'
    for scale in chain_scales:
        out.append(dict(name='ext%d' % (12 * scale), codes=ext_codes, line=line * scale, base=base * scale,
                        under=(under[0] * scale, under[1] * scale), table=build_table(ext, ext_codes, scale)))
        if scale == 1:
            out[-1]['twice'] = dict(name='ext24', line=2 * line, base=2 * base, under=(2 * under[0], 2 * under[1]))
    return out, licences, icons, marks


def words_le(data):
    data = data + bytes(-len(data) % 4)
    return [int.from_bytes(data[i:i + 4], 'little') for i in range(0, len(data), 4)]


def emit_words(ctype, name, words, comment):
    # 32-bit words are decimal: rebase_apply.py and rebase_independent_test.py read every hex token under src/ in a
    # stock window as a stock address, and packed glyph data lands there by chance. 16-bit values cannot reach a window.
    t = ['/* %s */\nstatic const %s %s[%d] = {\n' % (comment, ctype, name, len(words))]
    fmt = '0x%04x,' if ctype == 'uint16_t' else '%du,'
    per = WORDS_PER_LINE * (2 if ctype == 'uint16_t' else 1)
    for i in range(0, len(words), per):
        t.append(''.join(fmt % w for w in words[i:i + per]) + '\n')
    t.append('};\n')
    return ''.join(t)


def render_table(d):
    """The C text of one table: bitmap, glyph records, cmaps, descriptor and lv_font_t template."""
    t = []
    n = d['name']
    bitmap, words, cmaps = d['table']
    t.append('\n/* %s: %d glyphs, line height %d, base line %d; bitmap %d B, glyph_dsc %d B, %d cmaps */\n' % (
        n, len(d['codes']), d['line'], d['base'], len(bitmap), 4 * len(words), len(cmaps)))
    t.append(emit_words('uint32_t', 'tft_%s_bitmap' % n, words_le(bitmap), 'bitmap bytes as little-endian words'))
    t.append(emit_words('uint32_t', 'tft_%s_glyph' % n, words, 'glyph_dsc: two words per glyph id, id 0 reserved'))
    rows = []
    for k, (start, length, gid, offsets, kind) in enumerate(cmaps):
        if offsets is not None:
            t.append(emit_words('uint16_t', 'tft_%s_list%d' % (n, k), offsets,
                                'cmap %d: offsets from U+%04X' % (k, start)))
            rows.append('TFT_CMAP_SPARSE(0x%04x, %d, %d, tft_%s_list%d, %d),' % (start, length, gid, n, k, len(offsets)))
        else:
            rows.append('TFT_CMAP_RUN(0x%04x, %d, %d),' % (start, length, gid))
    t.append('static const TFTCmap tft_%s_cmaps[%d] = {\n' % (n, len(cmaps)) + '\n'.join(rows) + '\n};\n')
    t.append('static const TFTDsc tft_%s_dsc = TFT_DSC(tft_%s_bitmap, tft_%s_glyph, tft_%s_cmaps, %d);\n' % (
        n, n, n, n, len(cmaps)))
    # The clock and icon tables are in no font chain; a module that does not build such a font leaves them unused.
    unused = ' __attribute__((unused))' if n.startswith(('clk', 'ico', 'seg', 'dot', 'tbi')) else ''
    t.append('static const TFTFont tft_%s_font%s = TFT_FONT(&tft_%s_dsc, %d, %d, %d, %d);\n' % (
        n, unused, n, d['line'], d['base'], d['under'][0], d['under'][1]))
    return ''.join(t)


def render_twice(d):
    """The 24 px font template that shares a 12 px table; font_test.c's x2 callbacks do the doubling."""
    w = d['twice']
    return ('\n/* %s: the %s table, every measure and pixel doubled by font_test.c when it is drawn; line height %d, base '
            'line %d */\nstatic const TFTFont tft_%s_font = TFT_FONT(&tft_%s_dsc, %d, %d, %d, %d);\n' % (
                w['name'], d['name'], w['line'], w['base'], w['name'], d['name'], w['line'], w['base'], w['under'][0],
                w['under'][1]))


def render(ts):
    t = ['/* Generated by tools/font_tables.py; do not edit. Font test 1 (TMG21, a private experiment).\n',
         ' * Font Software: Fusion Pixel Font 12px Mono, release 2026.11.10 (latin and zh_hans BDF files),\n',
         ' * Copyright (c) 2022, TakWolf (https://takwolf.com), with glyphs from Ark Pixel Font, Cubic 11 and Galmuri.\n',
         ' * Licensed under the SIL Open Font License, Version 1.1; the licence texts are in LICENSES/ next to this file.\n',
         ' * This file is a Modified Version of the Font Software (a subset converted to 1 bpp tables, doubled for 24 px\n',
         ' * when drawn, digits and colon two, four, six and eight times for clocks%s, 46 TurboIO pixel icons added\n' % (
             ' with a redrawn plain zero' if CLOCK_PLAIN_ZERO else ''),
         ' * at U+E000..U+E02D twice and four times in board-only icon tables, and 6 marks at U+E02E..U+E033 in the 24 px\n',
         ' * one). It is named turbo-px12 here and is not the original font. The segment and dot-matrix clock tables\n',
         ' * (seg*, dot*) are not font glyphs: they are TurboIO drawings (assets/fonts/clock-tables.txt), and so are the plain\n',
         ' * zero (clock-digits.txt) and 15 signs in ext12 that the font lacks (pixel-signs.txt). */\n',
         '#ifndef TFT_FONT_TABLES_INC\n#define TFT_FONT_TABLES_INC\n',
         'TFT_NOTICE("%s");\n' % notice()]
    for d in ts:
        t.append(render_table(d))
        if 'twice' in d:
            t.append(render_twice(d))
    t.append('#endif\n')
    return ''.join(t)


def stored24():
    """{name: C text} of lat24 and cjk24 as stored tables: the lat12 and cjk12 glyphs, each pixel a 2 x 2 block, as
    font_tables.inc held them from TMG21 on; and of ext24, which no image ever stored. The tests compare the text drawn at 24 px with these tables."""
    out = {}
    for d in tables((1, 2))[0]:
        if d['name'] in ('lat24', 'cjk24', 'ext24'):
            out[d['name']] = render_table(d)
    return out


def icon_macro(name):
    return 'TB_ICON_' + ''.join(c if c.isalnum() else '_' for c in name.upper())


def render_icons_h(icons, marks):
    t = ['/* SPDX-License-Identifier: OFL-1.1 */\n',
         '/* Generated by tools/font_tables.py; do not edit. The TurboIO pixel icons (assets/fonts/pixel-icons.txt, the\n',
         ' * 12x12 ones in file order) as characters of the board-only icon tables tbi24 (24 px) and ico48 (48 px)\n',
         ' * (src/font-v1/font_tables.inc): TB_ICON_<NAME> is the code point, TB_ICON_<NAME>_U8 its UTF-8 bytes as a\n',
         ' * string literal. TB_MARK_<NAME>: the marks after them, in tbi24 only. No default-chain font holds them: a label\n',
         ' * draws them only in the board\'s own font (tb_icon_label, board-emu-v2). */\n',
         '#ifndef TB_ICONS_H\n#define TB_ICONS_H\n\n']
    for prefix, rows, base in (('TB_ICON_', icons, ICON_BASE), ('TB_MARK_', marks, ICON_BASE + len(icons))):
        for i, (name, _) in enumerate(rows):
            cp = base + i
            macro = prefix + ''.join(c if c.isalnum() else '_' for c in name.upper())
            u8 = ''.join('\\x%02x' % b for b in chr(cp).encode('utf-8'))
            t.append('#define %-26s 0x%04X\n#define %-26s "%s"\n' % (macro, cp, macro + '_U8', u8))
        if prefix == 'TB_ICON_':
            t.append('\n#define TB_ICON_COUNT %d\n\n' % len(icons))
    t.append('\n#define TB_MARK_COUNT %d\n\n#endif\n' % len(marks))
    return ''.join(t)


def sizes(ts):
    total = 0
    for d in ts:
        bitmap, words, cmaps = d['table']
        lists = sum(2 * len(c[3]) for c in cmaps if c[3] is not None)
        n = len(bitmap) + 4 * len(words) + lists + 0x14 * len(cmaps) + 0x14 + 0x24
        total += n
        print('%-6s glyphs %4d  bitmap %7d  glyph_dsc %6d  lists %5d  cmaps %2d  total %7d' % (
            d['name'], len(d['codes']), len(bitmap), 4 * len(words), lists, len(cmaps), n))
        if 'twice' in d:
            total += 0x24
            print('%-6s uses the %s table; its template %d' % (d['twice']['name'], d['name'], 0x24))
    print('all tables %d B (before alignment)' % total)


def main():
    global ARGS
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--inputs', help='the inputs folder (default: $TURBO_INPUTS)')
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--licenses', default=DEFAULT_LICENSES)
    ap.add_argument('--icons-h', default=DEFAULT_ICONS_H)
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--sizes', action='store_true')
    ap.add_argument('--stored24', metavar='FILE', help='write the stored form of lat24, cjk24 and ext24 to FILE and stop')
    ARGS = ap.parse_args()
    if ARGS.stored24:
        with open(ARGS.stored24, 'w', encoding='ascii') as f:
            f.write(''.join(stored24().values()))
        return 0
    ts, licences, icons, marks = tables()
    if ARGS.sizes:
        sizes(ts)
    text = render(ts).encode('ascii')
    files = {ARGS.out: text, ARGS.icons_h: render_icons_h(icons, marks).encode('ascii')}
    for name, (copy, _) in LICENSES.items():
        files[os.path.join(ARGS.licenses, copy)] = licences[name]
    if ARGS.check:
        bad = [os.path.relpath(p, ROOT) for p, data in files.items()
               if not os.path.exists(p) or open(p, 'rb').read() != data]
        if bad:
            print('font tables differ from the regeneration (run: python3 -I tools/font_tables.py): ' + ', '.join(bad))
            return 1
        print('FONT_TABLES_OK: font_tables.inc, tb_icons.h and %d licence texts match the regeneration' % len(LICENSES))
        return 0
    os.makedirs(ARGS.licenses, exist_ok=True)
    os.makedirs(os.path.dirname(ARGS.icons_h), exist_ok=True)
    for p, data in files.items():
        with open(p, 'wb') as f:
            f.write(data)
    print('wrote %s (%d bytes), %s and %d licence texts' % (os.path.relpath(ARGS.out, ROOT), len(text),
                                                         os.path.relpath(ARGS.icons_h, ROOT), len(LICENSES)))
    return 0


ARGS = None
if __name__ == '__main__':
    sys.exit(main())
