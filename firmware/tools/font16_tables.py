#!/usr/bin/env python3
"""Generate src/font-v1/font16_tables.inc: turbo-px16, the notification card's 16 px 1 bpp LVGL fmt_txt table, derived
from GNU Unifont 18.0.02.

TMG23 draws and measures the notification card's four text labels with a card-only 16 px font (src/notif-v1/notif_card.c,
made by tft_card16_font_new in src/font-v1/font_test.c). This tool writes its one table, the lv_font_t template, the
in-image notice (tft_uni16_notice: the font's name, the copyright notice and the whole license text), and
LICENSES/unifont-OFL.txt (the same text). Host only; standard library only; never connects to a device. The packing is
tools/font_tables.py's own (imported: tight ink boxes, 1 bpp MSB first, glyph_dsc words, cmaps; see its docstring).

Inputs, under $TURBO_INPUTS/fonts/unifont-18.0.02/, each pinned below by SHA-256 (any other byte stops the tool):
  unifont-18.0.02.bdf.gz   the upstream font file (https://ftp.gnu.org/gnu/unifont/unifont-18.0.02/); the BDF inside it
                           is pinned too
  unifont-18.0.02.tar.gz   the release tarball from the same folder. Read without extracting: its OFL-1.1.txt must equal
                           the OFL-1.1.txt below byte for byte, and its plane 0 placeholder sources (plane00-unassigned.hex,
                           pua.hex, plane00-nonprinting.hex) name code points that may never be selected
  OFL-1.1.txt              the license text from that tarball. It has no copyright line, so the license file is composed:
                           a header with the copyright notice, then this text unchanged
and from the font test's inputs (tools/font_tables.py, pinned there): list3500_elephantnose.txt, only to cross-check the
code point list.

The copyright notice comes from the BDF's COPYRIGHT property, which is pinned by SHA-256: the tool stops if the property
differs in any byte, and the notice it writes is the property's part before " License:", which must equal COPYRIGHT
below (the property's license clause names both of Unifont's licenses; only the OFL is used here).

License: the table, the .inc and LICENSES/unifont-OFL.txt are a Modified Version of the Font Software (a subset converted
to 1 bpp tables), licensed under the SIL Open Font License, Version 1.1, and distributed under that license only. The
table is named turbo-px16 and is presented as derived from GNU Unifont, never as GNU Unifont itself. Unifont declares no
Reserved Font Name. This script is original project code.

Glyph selection: by explicit lists only, both pinned by SHA-256; nothing is selected by range or block.
  tools/font16_codepoints.txt   the base list (one code point per line): the code points of today's tables (TMG22's
                                font_tables.py sets: the lat set, ASCII 0x20..0x7E, Latin-1 0xA0..0xFF without U+00AD and
                                U+2018 2019 201C 201D 2024 2025 2026 2027, and the cjk target, the 3,500 list, ASCII,
                                ASCII punctuation, GB2312 row 1 and U+FF01..FF5E); the tool checks it against those sets.
                                3,872 code points.
  tools/font16_additions.txt    three named blocks on top of the base list, each checked against its rule
                                (a cross-check, never a selection): [gb2312-level1] the 380 GB2312 level 1 hanzi (rows
                                16-55, B0A1..D7F9) the base list lacks, so the table holds all 3,755; [symbols]
                                18 symbols (en dash, bullet, euro, trade mark, circled 1 to 10, black heart, warning sign,
                                check mark, fullwidth yen); [named-exceptions] 24 chat interjections outside level 1, each
                                an exception named by code point. 422 code points.
                                Then four script blocks, each every assigned code point of its
                                Unicode block(s) that is not a mark (Mn, Me, Cf), less the base list (SCRIPT_BLOCKS):
                                [latin-ext-a] U+0100..017F, 128; [greek] U+0370..03FF, 135; [cyrillic] U+0400..04FF,
                                249; [ipa] U+0250..02FF (IPA Extensions and Spacing Modifier Letters), 174. 686 code
                                points, every one an 8 px cell in Unifont.
                                Then three blocks of single characters (NAMED_BLOCKS): [signs] 33, [hanzi] 5 and
                                [romanian] 4.
The union is 5,022 code points; Unifont has one glyph per code point, so one table holds them all. Every selected glyph
must be in plane 0, outside the private use area, absent from the three placeholder sources, not shaped like Unifont's
hex-digit placeholder box, not a combining or format mark (general category Mn, Me or Cf: LVGL draws each code point in
its own cell and never combines), and an 8x16 or 16x16 cell (DWIDTH 8 / BBX 8 16 0 -2 or DWIDTH 16 / BBX 16 16 0 -2);
otherwise the tool stops. The table must also fit stock's fmt_txt fields: at most 511 cmaps (cmap_num is 9 bits; 512
would spill into the bpp bits of TFT_DSC_BITS) and every cmap's glyph_id_start below 65,536 (a u16 field; a larger id
would be truncated); otherwise the tool stops. Advances are Unifont's own: 32 code points that today's tables draw full
width are 8 px wide here (27 GB2312 row 1 symbols and 5 Latin-1 signs), and of the added symbols the en dash, bullet,
euro, trade mark, black heart and check mark are 8 px wide too; the card accepts the half-width look, and the layout
measures with these same widths.
Metrics: line height 18 and base line 3 (the 16 px cell, ascent 14 and descent 2, with one free row above and one below;
at a 16 px pitch lines of hanzi would touch), underline -2 / 1 from the BDF.

usage: font16_tables.py [--inputs DIR] [--out INC] [--licenses DIR] [--check] [--sizes]
  --check   write nothing; exit 1 unless the .inc and the license file equal the regeneration byte for byte
  --sizes   print the table's byte counts
"""
import argparse
import gzip
import hashlib
import io
import os
import sys
import tarfile
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import font_tables as G  # noqa: E402  (the packer, the cmap builder, the emitters and the 3,500 list loader)

ROOT = os.path.normpath(os.path.join(HERE, '..'))
DEFAULT_OUT = os.path.join(ROOT, 'src', 'font-v1', 'font16_tables.inc')
DEFAULT_LICENSES = os.path.join(ROOT, 'src', 'font-v1', 'LICENSES')
FONT_DIR = os.path.join('fonts', 'unifont-18.0.02')
GZ_NAME = 'unifont-18.0.02.bdf.gz'
GZ_SHA256 = '3d73068bacf35522cd5f6d13bdc7491f933e320a7c04662162b61b05700085aa'
BDF_SHA256 = '3a57d60d5824ee760dcfb6d3c3b0927454633addd144f1815e5eaddad6c162c2'
TAR_NAME = 'unifont-18.0.02.tar.gz'
TAR_SHA256 = 'a36f000d6f465880a285c0b9aa45bcbed66fb9a217e9d593efc81e8b7066f8c7'
TAR_OFL = 'unifont-18.0.02/OFL-1.1.txt'
TAR_PLACEHOLDER_SOURCES = ('unifont-18.0.02/font/plane00/plane00-unassigned.hex', 'unifont-18.0.02/font/plane00/pua.hex',
                           'unifont-18.0.02/font/plane00/plane00-nonprinting.hex')
OFL_NAME = 'OFL-1.1.txt'
OFL_SHA256 = '869692af094c57fb7258c57fe26820c759319603321d0ffeb278de3651763ded'
COPYRIGHT_PROPERTY_SHA256 = 'f816f91b2dc83b663ae5c515bed66d78a0602fbe7bb875e55ece7fc13e008317'   # the whole property
COPYRIGHT = ('Copyright (C) 1998-2026 Roman Czyborra, Paul Hardy, Qianqian Fang, Andrew Miller, Johnnie Weaver, '
             'David Corbett, Ælla Chiana Moskopp, Rebecca Bettencourt, Minseo Lee, Ho-Seok Ee, et al.')
CODEPOINTS = os.path.join(HERE, 'font16_codepoints.txt')
CODEPOINTS_SHA256 = 'd948f09102c6d80f8b586e689de597bec6255e4082f7e62741d40c1bfca701ef'
ADDITIONS = os.path.join(HERE, 'font16_additions.txt')
ADDITIONS_SHA256 = 'b73616216a42770fa037ab768484ebca6054beb1d0908af09016a3d90a48391a'
ADDITION_BLOCKS = (('gb2312-level1', 380), ('symbols', 18), ('named-exceptions', 24),   # in file order, with sizes
                   ('latin-ext-a', 128), ('greek', 135), ('cyrillic', 249), ('ipa', 174),
                   ('signs', 33), ('hanzi', 5), ('romanian', 4))
SCRIPT_BLOCKS = {   # block name -> the Unicode ranges its rule takes (assigned, no Mn/Me/Cf, not in the base list)
    'latin-ext-a': ((0x0100, 0x017F),), 'greek': ((0x0370, 0x03FF),), 'cyrillic': ((0x0400, 0x04FF),),
    'ipa': ((0x0250, 0x02AF), (0x02B0, 0x02FF)),
}
NAMED_REASON = 'chat interjection, owner-approved exception'
SYMBOLS = (0x2013, 0x2022, 0x20AC, 0x2122) + tuple(range(0x2460, 0x246A)) + (0x2665, 0x26A0, 0x2713, 0xFFE5)
NAMED_BLOCKS = {   # block name -> its code points: single characters outside every rule above
    'signs': (0x1E9E, 0x2010, 0x2011, 0x2014, 0x201A, 0x201E, 0x2039, 0x203A, 0x20A9, 0x20B9,
              0x2109, 0x2121, 0x2153, 0x2154, 0x2194, 0x2196, 0x2197, 0x2198, 0x2199, 0x21D2, 0x2206,
              0x2212, 0x25AA, 0x25AB, 0x25B6, 0x25BA, 0x25BC, 0x25C0, 0x25E6, 0x2661,
              0x266A, 0x266B, 0x2717),
    'hanzi': (0x3007, 0x54BB, 0x5608, 0x8046, 0x8654), 'romanian': (0x0218, 0x0219, 0x021A, 0x021B),
}
MARK_CATEGORIES = ('Mn', 'Me', 'Cf')   # combining marks, enclosing marks, format characters: never selected
CMAP_MAX = 511            # stock fmt_txt cmap_num is 9 bits (ubfx #0,#9 at 0x10574548)
GLYPH_ID_START_MAX = 0xFFFF   # a cmap's glyph_id_start is a u16
LICENSE_COPY = 'unifont-OFL.txt'   # under LICENSES/
NAME = 'uni16'
LINE, BASE = 18, 3
BASE_COUNT = 3872
CODE_POINT_COUNT = 5022
LICENSE_HEADER = (
    'turbo-px16 is derived from GNU Unifont 18.0.02 (https://unifoundry.com/unifont/, '
    'https://ftp.gnu.org/gnu/unifont/unifont-18.0.02/). It is a Modified Version of the Font Software: a subset '
    'converted to 1 bpp tables (firmware/src/font-v1/font16_tables.inc in the Turbo-IO source). It is not GNU Unifont '
    'itself.\n\n'
    '%s\n\n'
    'GNU Unifont is dual-licensed. turbo-px16 is licensed under the SIL Open Font License, Version 1.1, and is '
    'distributed under that license only. No Reserved Font Name is declared. The license text follows, unchanged from '
    'the GNU Unifont 18.0.02 release (OFL-1.1.txt).\n\n')
INC_HEADER = (
    '/* Generated by tools/font16_tables.py; do not edit.\n'
    ' * turbo-px16, derived from GNU Unifont 18.0.02 (https://unifoundry.com/unifont/): the TMG23 notification card\'s\n'
    ' * 16 px font.\n'
    ' * %s\n'
    ' * This file is a Modified Version of the Font Software (a subset converted to 1 bpp tables), named turbo-px16; it is\n'
    ' * not GNU Unifont itself. It is licensed under the SIL Open Font License, Version 1.1, and distributed under that\n'
    ' * license only. The license text, with the copyright notice, is in LICENSES/unifont-OFL.txt and in tft_uni16_notice\n'
    ' * below. The license of the rest of this repository does not apply to this file.\n'
    ' */\n')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def stop(msg):
    raise SystemExit('font16_tables: ' + msg)


def inputs_dir(given=None):
    base = given or os.environ.get('TURBO_INPUTS')
    if not base:
        stop('TURBO_INPUTS is not set (or pass --inputs)')
    return base


def read_tar(data):
    """{member: bytes} for the license text and the placeholder sources of the pinned tarball (never extracted)."""
    out = {}
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as t:
        for name in (TAR_OFL,) + TAR_PLACEHOLDER_SOURCES:
            f = t.extractfile(name)
            if f is None:
                stop('the tarball has no regular file %s' % name)
            out[name] = f.read()
    return out


def load_inputs(base):
    """(BDF bytes, OFL text bytes, {placeholder code point: source file}, the 3,500 list), every one checked."""
    d = os.path.join(base, FONT_DIR)
    gz = open(os.path.join(d, GZ_NAME), 'rb').read()
    if sha(gz) != GZ_SHA256:
        stop('%s is not the pinned file' % GZ_NAME)
    bdf = gzip.decompress(gz)
    if sha(bdf) != BDF_SHA256:
        stop('the BDF in %s is not the pinned file' % GZ_NAME)
    ofl = open(os.path.join(d, OFL_NAME), 'rb').read()
    if sha(ofl) != OFL_SHA256:
        stop('%s is not the pinned license text' % OFL_NAME)
    tar = open(os.path.join(d, TAR_NAME), 'rb').read()
    if sha(tar) != TAR_SHA256:
        stop('%s is not the pinned release tarball' % TAR_NAME)
    members = read_tar(tar)
    if members[TAR_OFL] != ofl:
        stop('%s is not the tarball\'s %s' % (OFL_NAME, TAR_OFL))
    excluded = {}
    for name in TAR_PLACEHOLDER_SOURCES:
        for line in members[name].decode('ascii').splitlines():
            if line.strip():
                excluded.setdefault(int(line.split(':', 1)[0], 16), os.path.basename(name))
    _, _, hanzi = G.load_inputs(os.path.join(base, G.FONT_DIR))
    return bdf, ofl, excluded, hanzi


def parse_bdf(data):
    """font_tables.parse_bdf's result for a BDF whose property strings may hold UTF-8 (Unifont's COPYRIGHT), and that
    COPYRIGHT property without its quotes (None if absent). Glyph data and every other line are ASCII."""
    copyright_ = None
    lines = data.decode('utf-8').splitlines()
    for line in lines:
        if line.startswith('COPYRIGHT '):
            copyright_ = line[len('COPYRIGHT '):].strip()
            if len(copyright_) >= 2 and copyright_[0] == copyright_[-1] == '"':
                copyright_ = copyright_[1:-1]
            break
        if line.startswith('STARTCHAR'):
            break
    ascii_part = '\n'.join(l for l in lines if l.isascii()).encode('ascii')
    glyphs, props = G.parse_bdf(ascii_part)
    return glyphs, props, copyright_


def check_copyright(prop):
    """The copyright notice (COPYRIGHT), after checking that the BDF's COPYRIGHT property is the pinned string."""
    if prop is None or sha(prop.encode('utf-8')) != COPYRIGHT_PROPERTY_SHA256:
        stop('the BDF COPYRIGHT property is not the pinned string: %r' % (prop,))
    if prop.split(' License:', 1)[0] != COPYRIGHT or ' License: SIL Open Font License version 1.1' not in prop:
        stop('the BDF COPYRIGHT property does not start with the expected copyright notice')
    return COPYRIGHT


def read_codepoints(path=CODEPOINTS):
    """The explicit code point list: one 'U+XXXX' per line, '#' lines are comments; pinned by SHA-256."""
    data = open(path, 'rb').read()
    if sha(data) != CODEPOINTS_SHA256:
        stop('%s is not the pinned list (sha256 %s)' % (os.path.basename(path), sha(data)))
    out = []
    for line in data.decode('ascii').splitlines():
        if line.startswith('#') or not line.strip():
            continue
        if not (line.startswith('U+') and len(line) == 6):
            stop('bad code point line %r' % line)
        out.append(int(line[2:], 16))
    if out != sorted(set(out)):
        stop('the code point list is not sorted and unique')
    return out


def rule_codepoints(hanzi):
    """The code points of today's tables (TMG22's lat and cjk sets): a cross-check of the explicit list, never a
    selection."""
    ascii_ = list(range(0x20, 0x7F))
    lat = set(ascii_) | (set(range(0xA0, 0x100)) - {0xAD}) | set(G.LAT_PUNCT)
    row1 = {ord(bytes([0xA1, b]).decode('gb2312')) for b in range(0xA1, 0xFF)}
    punct = {c for c in ascii_ if not chr(c).isalnum() and c != 0x20}
    cjk = set(hanzi) | set(ascii_) | punct | row1 | set(range(0xFF01, 0xFF5F))
    assert len(lat) == 198 and len(cjk) == 3781, (len(lat), len(cjk))
    return sorted(lat | cjk)


def read_additions(path=ADDITIONS):
    """[(block name, [code points])] of the additions list, in file order; pinned by SHA-256. A line is a comment ('#'),
    a block header ('[name]'), 'U+XXXX', or, in the named-exceptions block only, 'U+XXXX ' followed by the reason."""
    data = open(path, 'rb').read()
    if sha(data) != ADDITIONS_SHA256:
        stop('%s is not the pinned additions list (sha256 %s)' % (os.path.basename(path), sha(data)))
    blocks = []
    for line in data.decode('ascii').splitlines():
        if line.startswith('#') or not line.strip():
            continue
        if line.startswith('[') and line.endswith(']'):
            blocks.append((line[1:-1], []))
            continue
        if not blocks:
            stop('additions line %r before any block' % line)
        named = blocks[-1][0] == 'named-exceptions'
        want = 6 + (len(NAMED_REASON) + 1 if named else 0)
        if not (line.startswith('U+') and len(line) == want and (not named or line[6:] == ' ' + NAMED_REASON)):
            stop('bad additions line %r in block %s' % (line, blocks[-1][0]))
        blocks[-1][1].append(int(line[2:6], 16))
    if [(n, len(c)) for n, c in blocks] != list(ADDITION_BLOCKS):
        stop('the additions blocks are %s, not %s' % ([(n, len(c)) for n, c in blocks], list(ADDITION_BLOCKS)))
    for name, codes in blocks:
        if codes != sorted(set(codes)):
            stop('the additions block %s is not sorted and unique' % name)
    return blocks


def gb2312_level1():
    """The GB2312 level 1 hanzi (rows 16-55, bytes B0A1..D7F9), by Python's gb2312 codec: 3,755 code points."""
    out = []
    for hi in range(0xB0, 0xD8):
        for lo in range(0xA1, 0xFF):
            try:
                out.append(ord(bytes([hi, lo]).decode('gb2312')))
            except UnicodeDecodeError:
                pass
    assert len(out) == len(set(out)) == 3755 and all(0x4E00 <= c <= 0x9FFF for c in out), len(out)
    return sorted(out)


def check_additions(base, blocks):
    """Each additions block against its rule (a cross-check of the explicit list, never a selection); the union of the
    blocks. Stops on any difference."""
    b = dict(blocks)
    level1 = gb2312_level1()
    if b.get('gb2312-level1') != sorted(set(level1) - set(base)):
        stop('the gb2312-level1 block is not the GB2312 level 1 hanzi the base list lacks')
    if b.get('symbols') != sorted(SYMBOLS):
        stop('the symbols block is not the 18 symbols')
    named = b.get('named-exceptions') or []
    clash = sorted(set(named) & (set(base) | set(level1) | set(SYMBOLS)))
    if clash or not all(0x4E00 <= c <= 0x9FFF for c in named):
        stop('a named exception is in the base list, GB2312 level 1 or the symbols, or not a CJK ideograph: %s' % (
            ['U+%04X' % c for c in clash] or ['U+%04X' % c for c in named if not 0x4E00 <= c <= 0x9FFF]))
    for name, ranges in SCRIPT_BLOCKS.items():
        if b.get(name) != script_rule(ranges, base):
            stop('the %s block is not every assigned, non-mark code point of %s less the base list' % (
                name, ', '.join('U+%04X..U+%04X' % r for r in ranges)))
    for name, want in NAMED_BLOCKS.items():
        if b.get(name) != list(want):
            stop('the %s block is not the characters named in NAMED_BLOCKS' % name)
    union = set()
    for _, codes in blocks:
        if union & set(codes):
            stop('the additions blocks overlap')
        union |= set(codes)
    return sorted(union)


def script_rule(ranges, base):
    """The code points of a script block's rule: assigned (general category not Cn), not a mark (MARK_CATEGORIES),
    not in the base list, in the given Unicode ranges; sorted."""
    return [c for lo, hi in ranges for c in range(lo, hi + 1)
            if unicodedata.category(chr(c)) not in ('Cn',) + MARK_CATEGORIES and c not in set(base)]


def check_limits(cmaps):
    """Stop unless stock's fmt_txt can hold the cmaps: at most CMAP_MAX of them, and every glyph_id_start in 1..65,535."""
    if len(cmaps) > CMAP_MAX:
        stop('%d cmaps: stock fmt_txt holds at most %d (cmap_num is 9 bits)' % (len(cmaps), CMAP_MAX))
    big = ['U+%04X' % c[0] for c in cmaps if not 0 < c[2] <= GLYPH_ID_START_MAX]
    if big:
        stop('cmap glyph_id_start out of the u16 range at %s' % ', '.join(big[:4]))


def is_placeholder(glyph):
    """Unifont's hex-digit placeholder box (plane00-unassigned.hex): a 16x16 cell with rows 0 and 15 empty, rows 1, 7, 8
    and 14 = 0x7FFE, and columns 1 and 14 inked in rows 1..14."""
    dw, bbx, rows = glyph
    if dw != 16 or tuple(bbx) != (16, 16, 0, -2) or len(rows) != 16:
        return False
    return (rows[0] == rows[15] == 0 and rows[1] == rows[7] == rows[8] == rows[14] == 0x7FFE
            and all(r & (1 << 14) and r & (1 << 1) for r in rows[1:15]))


def check_selection(codes, glyphs, excluded):
    """Stop unless every selected code point has a real plane 0 glyph in an 8x16 or 16x16 cell and is no combining or
    format mark."""
    bad = []
    for c in codes:
        if c >= 0x10000:
            bad.append('U+%04X is outside plane 0' % c)
        elif 0xE000 <= c <= 0xF8FF:
            bad.append('U+%04X is a private use code point' % c)
        elif c in excluded:
            bad.append('U+%04X comes from %s' % (c, excluded[c]))
        elif unicodedata.category(chr(c)) in MARK_CATEGORIES:
            bad.append('U+%04X is a combining or format mark (%s)' % (c, unicodedata.category(chr(c))))
        elif c not in glyphs:
            bad.append('U+%04X is not in the BDF' % c)
        elif is_placeholder(glyphs[c]):
            bad.append('U+%04X is a placeholder box' % c)
        elif (glyphs[c][0], tuple(glyphs[c][1])) not in ((8, (8, 16, 0, -2)), (16, (16, 16, 0, -2))):
            bad.append('U+%04X has DWIDTH %d BBX %s' % (c, glyphs[c][0], glyphs[c][1]))
    if bad:
        stop('selected glyphs refused: ' + '; '.join(bad[:8]) + (' ...' if len(bad) > 8 else ''))


def tables():
    bdf, ofl, excluded, hanzi = load_inputs(inputs_dir(ARGS.inputs))
    glyphs, props, copyright_ = parse_bdf(bdf)
    notice = check_copyright(copyright_)
    assert (props['PIXEL_SIZE'], props['FONT_ASCENT'], props['FONT_DESCENT']) == (16, 14, 2), props
    assert (props['UNDERLINE_POSITION'], props['UNDERLINE_THICKNESS']) == (-2, 1), props
    base = read_codepoints()
    if len(base) != BASE_COUNT or base != rule_codepoints(hanzi):
        stop('the code point list (%d) is not the code points of today\'s tables' % len(base))
    added = check_additions(base, read_additions())
    if set(added) & set(base):
        stop('the additions overlap the base list')
    codes = sorted(set(base) | set(added))
    if len(codes) != CODE_POINT_COUNT:
        stop('%d code points selected, %d expected' % (len(codes), CODE_POINT_COUNT))
    check_selection(codes, glyphs, excluded)
    for c in codes:   # every glyph's ink stays inside the 16 px cell (rows -2..13 around the baseline)
        adv, bw, bh, ox, oy, _ = G.tight(glyphs[c])
        if not (adv in (8, 16) and (bw == 0 or (ox >= 0 and ox + bw <= adv and oy >= -2 and oy + bh <= 14))):
            stop('U+%04X ink leaves its cell' % c)
    table = G.build_table(glyphs, codes, 1)
    check_limits(table[2])
    return dict(codes=codes, table=table,
                under=(props['UNDERLINE_POSITION'], props['UNDERLINE_THICKNESS'])), notice, ofl


def license_file(notice, ofl):
    return (LICENSE_HEADER % notice).encode('utf-8') + ofl


def c_string(data):
    """A C string literal for bytes: printable ASCII as is (with \\ and " escaped), every other byte as a 3-digit octal
    escape (never hex: rebase_apply.py reads hex tokens under src/ as stock addresses), split every 100 source bytes."""
    out, line = [], []
    for b in data:
        if b in (0x22, 0x5C):
            line.append('\\' + chr(b))
        elif 0x20 <= b < 0x7F:
            line.append(chr(b))
        else:
            line.append('\\%03o' % b)
        if sum(len(x) for x in line) >= 100:
            out.append('"%s"' % ''.join(line))
            line = []
    if line:
        out.append('"%s"' % ''.join(line))
    return '\n'.join(out)


def render(t, notice, ofl):
    bitmap, words, cmaps = t['table']
    out = [INC_HEADER % notice,
           '#ifndef TFT_FONT16_TABLES_INC\n#define TFT_FONT16_TABLES_INC\n',
           '/* The in-image notice: the font\'s name, the copyright notice and the whole license text, the bytes of\n'
           ' * LICENSES/unifont-OFL.txt (OFL condition 2). Kept by the attribute; tests/notif_card_image_test.py finds it\n'
           ' * in the linked AP image. */\n',
           '__attribute__((used)) static const char tft_uni16_notice[] =\n', c_string(license_file(notice, ofl)), ';\n']
    out.append('\n/* %s: %d glyphs, line height %d, base line %d; bitmap %d B, glyph_dsc %d B, %d cmaps */\n' % (
        NAME, len(t['codes']), LINE, BASE, len(bitmap), 4 * len(words), len(cmaps)))
    out.append(G.emit_words('uint32_t', 'tft_%s_bitmap' % NAME, G.words_le(bitmap), 'bitmap bytes as little-endian words'))
    out.append(G.emit_words('uint32_t', 'tft_%s_glyph' % NAME, words, 'glyph_dsc: two words per glyph id, id 0 reserved'))
    rows = []
    for k, (start, length, gid, offsets, kind) in enumerate(cmaps):
        if offsets is not None:
            out.append(G.emit_words('uint16_t', 'tft_%s_list%d' % (NAME, k), offsets, 'cmap %d: offsets from U+%04X' % (k, start)))
            rows.append('TFT_CMAP_SPARSE(0x%04x, %d, %d, tft_%s_list%d, %d),' % (start, length, gid, NAME, k, len(offsets)))
        else:
            rows.append('TFT_CMAP_RUN(0x%04x, %d, %d),' % (start, length, gid))
    out.append('static const TFTCmap tft_%s_cmaps[%d] = {\n' % (NAME, len(cmaps)) + '\n'.join(rows) + '\n};\n')
    out.append('static const TFTDsc tft_%s_dsc = TFT_DSC(tft_%s_bitmap, tft_%s_glyph, tft_%s_cmaps, %d);\n' % (
        NAME, NAME, NAME, NAME, len(cmaps)))
    out.append('static const TFTFont tft_%s_font = TFT_FONT(&tft_%s_dsc, %d, %d, %d, %d);\n' % (
        NAME, NAME, LINE, BASE, t['under'][0], t['under'][1]))
    out.append('#endif\n')
    return ''.join(out)


def sizes(t, notice_bytes):
    bitmap, words, cmaps = t['table']
    lists = sum(2 * len(c[3]) for c in cmaps if c[3] is not None)
    n = len(bitmap) + 4 * len(words) + lists + 0x14 * len(cmaps) + 0x14 + 0x24
    print('%-6s glyphs %4d  bitmap %7d  glyph_dsc %6d  lists %5d  cmaps %2d  total %7d' % (
        NAME, len(t['codes']), len(bitmap), 4 * len(words), lists, len(cmaps), n))
    print('notice %d B; table and notice %d B (before alignment)' % (notice_bytes, n + notice_bytes))


def main():
    global ARGS
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--inputs', help='the inputs folder (default: $TURBO_INPUTS)')
    ap.add_argument('--out', default=DEFAULT_OUT)
    ap.add_argument('--licenses', default=DEFAULT_LICENSES)
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--sizes', action='store_true')
    ARGS = ap.parse_args()
    t, notice, ofl = tables()
    lic = license_file(notice, ofl)
    if ARGS.sizes:
        sizes(t, len(lic) + 1)
    text = render(t, notice, ofl).encode('utf-8')
    files = {ARGS.out: text, os.path.join(ARGS.licenses, LICENSE_COPY): lic}
    if ARGS.check:
        bad = [os.path.relpath(p, ROOT) for p, data in files.items()
               if not os.path.exists(p) or open(p, 'rb').read() != data]
        if bad:
            print('font16 table differs from the regeneration (run: python3 -I tools/font16_tables.py): ' + ', '.join(bad))
            return 1
        print('FONT16_TABLES_OK: font16_tables.inc and LICENSES/%s match the regeneration' % LICENSE_COPY)
        return 0
    os.makedirs(ARGS.licenses, exist_ok=True)
    for p, data in files.items():
        with open(p, 'wb') as f:
            f.write(data)
    print('wrote %s (%d bytes) and LICENSES/%s' % (os.path.relpath(ARGS.out, ROOT), len(text), LICENSE_COPY))
    return 0


ARGS = None
if __name__ == '__main__':
    sys.exit(main())
