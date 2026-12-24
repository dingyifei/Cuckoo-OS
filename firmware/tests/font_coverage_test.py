#!/usr/bin/env python3
"""Which scripts our pixel tables draw, per surface, pinned so that any change of coverage is a deliberate one.

Host only; standard library only; no device I/O; needs no inputs (it reads the committed .inc files only).

Surfaces (src/font-v1/font_test.c):
  chain20  the 20 px pair: every 12 px table the shim installs ahead of stock Roboto 20 (the 18 px pair is the same)
  chain24  the 24 px pair: the same tables, doubled when they are drawn; must hold exactly chain20's code points
  card16   turbo-px16 (uni16): the notification card, the Music page's 16 px rows, and RayNeo's pages where the text size
           puts it: 18 and 20 px at Medium, 24 px at Small (there the pairs are drawn at 18 and 20 px and at 24 px)
A code point a surface lacks falls through to stock's vector fonts (FreeType) at the full nominal size, so a line that
mixes both shows pixel and smooth glyphs side by side.

The chain's fonts are read from font_test.c itself (the install() calls in tft_preload_shim), not retyped here, each
font's table from its template in font_tables.inc (text24: the 24 px templates name the 12 px tables), and the code points from the cmaps of the emitted C text (this test's own reader: RUN = a whole range, SPARSE = range_start
plus each u16 offset). For each Unicode block in BLOCKS the count of code points each surface holds is compared with
EXPECTED; a mismatch fails and prints the new count, so a table change must update EXPECTED in the same commit. Also:
no surface holds a combining or format mark (Mn, Me, Cf; LVGL draws each code point in its own cell), and none holds a
code point outside plane 0.

Run: python3 -I tests/font_coverage_test.py [--report]
"""
import os
import re
import sys
import unicodedata

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SRC = os.path.join(FW, 'src', 'font-v1')

BLOCKS = (   # (name, first, last): the blocks the font work is measured on
    ('basic-latin', 0x0020, 0x007E), ('latin-1', 0x00A0, 0x00FF), ('latin-ext-a', 0x0100, 0x017F),
    ('latin-ext-b', 0x0180, 0x024F), ('ipa', 0x0250, 0x02AF), ('modifier-letters', 0x02B0, 0x02FF),
    ('combining', 0x0300, 0x036F), ('greek', 0x0370, 0x03FF), ('cyrillic', 0x0400, 0x04FF),
    ('hebrew', 0x0590, 0x05FF), ('arabic', 0x0600, 0x06FF), ('thai', 0x0E00, 0x0E7F),
    ('hangul-jamo', 0x1100, 0x11FF), ('phonetic-ext', 0x1D00, 0x1DBF), ('latin-ext-additional', 0x1E00, 0x1EFF),
    ('greek-ext', 0x1F00, 0x1FFF), ('general-punct', 0x2000, 0x206F), ('currency', 0x20A0, 0x20CF),
    ('letterlike', 0x2100, 0x214F), ('arrows', 0x2190, 0x21FF), ('math', 0x2200, 0x22FF), ('enclosed-alnum', 0x2460, 0x24FF),
    ('box-geometric', 0x2500, 0x25FF), ('misc-symbols-dingbats', 0x2600, 0x27BF), ('cjk-punct', 0x3000, 0x303F),
    ('kana', 0x3040, 0x30FF), ('bopomofo', 0x3100, 0x312F), ('hangul-compat-jamo', 0x3130, 0x318F),
    ('cjk-ideographs', 0x4E00, 0x9FFF), ('hangul-syllables', 0xAC00, 0xD7A3), ('private-use', 0xE000, 0xF8FF),
    ('fullwidth', 0xFF00, 0xFFEF), ('emoji', 0x1F000, 0x1FAFF),
)
# block -> (chain20 = chain24, card16): the tree's coverage (the default-chain tables with ext12, and the card's
# turbo-px16 with its additions and four script blocks). 0 = that surface draws the whole block
# from stock's fonts.
EXPECTED = {
    'basic-latin': (95, 95), 'latin-1': (95, 95), 'latin-ext-a': (126, 128), 'latin-ext-b': (115, 4), 'ipa': (0, 96),
    'modifier-letters': (0, 80), 'combining': (0, 0), 'greek': (99, 135), 'cyrillic': (151, 249), 'hebrew': (0, 0),
    'arabic': (0, 0), 'thai': (0, 0), 'hangul-jamo': (0, 0), 'phonetic-ext': (0, 0), 'latin-ext-additional': (1, 1),
    'greek-ext': (0, 0), 'general-punct': (23, 23), 'currency': (3, 3), 'letterlike': (5, 5), 'arrows': (10, 10),
    'math': (9, 31), 'enclosed-alnum': (10, 10), 'box-geometric': (16, 16), 'misc-symbols-dingbats': (11, 11), 'cjk-punct': (21, 21), 'kana': (1, 1),
    'bopomofo': (0, 0), 'hangul-compat-jamo': (0, 0), 'cjk-ideographs': (3908, 3908), 'hangul-syllables': (0, 0),
    'private-use': (0, 0), 'fullwidth': (97, 97), 'emoji': (0, 0),
}
TOTALS = {'chain20': 4799, 'card16': 5022}   # every code point each surface holds, in or out of BLOCKS
failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
    return cond


def coverage(path):
    """{table name: set of code points} of every TFTCmap array in a generated .inc (this test's own reader)."""
    text = open(path, encoding='utf-8').read()
    lists = {}
    for m in re.finditer(r'static const uint16_t (tft_\w+_list\d+)\[(\d+)\] = \{\n(.*?)\};', text, re.S):
        vals = [int(v, 16) for v in re.findall(r'0x([0-9a-f]{4})', m.group(3))]
        check(len(vals) == int(m.group(2)), '%s: %d values, %s declared' % (m.group(1), len(vals), m.group(2)))
        lists[m.group(1)] = vals
    out = {}
    for m in re.finditer(r'static const TFTCmap tft_(\w+)_cmaps\[(\d+)\] = \{\n(.*?)\};', text, re.S):
        rows, cps = m.group(3).strip().splitlines(), set()
        check(len(rows) == int(m.group(2)), 'tft_%s_cmaps: %d rows, %s declared' % (m.group(1), len(rows), m.group(2)))
        for r in rows:
            a = re.fullmatch(r'TFT_CMAP_RUN\(0x([0-9a-f]+), (\d+), (\d+)\),', r)
            b = re.fullmatch(r'TFT_CMAP_SPARSE\(0x([0-9a-f]+), (\d+), (\d+), (tft_\w+), (\d+)\),', r)
            if a:
                cps |= set(range(int(a.group(1), 16), int(a.group(1), 16) + int(a.group(2))))
            elif check(b is not None and b.group(4) in lists, 'tft_%s_cmaps: unreadable row %r' % (m.group(1), r)):
                cps |= {int(b.group(1), 16) + o for o in lists[b.group(4)]}
        out[m.group(1)] = cps
    return out


def chain_tables():
    """(20 px tables, 24 px tables) in chain order: the fonts of the install() calls of tft_preload_shim in font_test.c,
    and the table each font's template in font_tables.inc names."""
    text = open(os.path.join(SRC, 'font_test.c'), encoding='utf-8').read()
    m = re.search(r'^void tft_preload_shim\(void\)\n\{\n(.*?)^\}', text, re.S | re.M)
    if not check(m is not None, 'font_test.c: no tft_preload_shim'):
        return [], []
    table = dict(re.findall(r'static const TFTFont tft_(\w+)_font\b[^=]*= TFT_FONT\(&tft_(\w+)_dsc,',
                            open(os.path.join(SRC, 'font_tables.inc'), encoding='utf-8').read()))
    calls = {size: [table.get(n) for n in re.findall(r'&tft_(\w+)_font', args)]
             for size, args in re.findall(r'install\((\w+), ([^;]*)\);', m.group(1))}
    check(sorted(calls) == ['TFT_SIZE_NOTE', 'TIO_STOCK_FONT_SIZE_TEXT', 'TIO_STOCK_FONT_SIZE_TITLE'], 'install calls: %s' % sorted(calls))
    t20 = calls.get('TIO_STOCK_FONT_SIZE_TEXT', [])
    check(calls.get('TFT_SIZE_NOTE') == t20, 'the 18 px pair is not the 20 px pair: %s / %s' % (calls.get('TFT_SIZE_NOTE'), t20))
    return t20, calls.get('TIO_STOCK_FONT_SIZE_TITLE', [])


def main():
    tables = coverage(os.path.join(SRC, 'font_tables.inc'))
    tables.update(coverage(os.path.join(SRC, 'font16_tables.inc')))
    t20, t24 = chain_tables()
    check(t20 and all(n and n.endswith('12') for n in t20) and t20 == t24,
          'the 24 px chain does not use the 20 px chain\'s tables: %s / %s' % (t20, t24))
    surf = {'chain20': set().union(*(tables.get(n, set()) for n in t20)),
            'chain24': set().union(*(tables.get(n, set()) for n in t24)), 'card16': tables.get('uni16', set())}
    check(surf['chain20'] == surf['chain24'], 'chain24 holds other code points than chain20')
    hanzi = {n: {c for c in cps if 0x4E00 <= c <= 0x9FFF} for n, cps in surf.items()}
    check(hanzi['chain20'] == hanzi['card16'], 'a name is in pixels at one size and not at the other: %s' % ''.join(map(chr, sorted(hanzi['chain20'] ^ hanzi['card16'])[:20])))
    for name, cps in surf.items():
        marks = sorted(c for c in cps if c < 0x110000 and unicodedata.category(chr(c)) in ('Mn', 'Me', 'Cf'))
        check(not marks, '%s holds combining or format marks: %s' % (name, ' '.join('U+%04X' % c for c in marks[:8])))
        check(all(c < 0x10000 for c in cps), '%s holds a code point outside plane 0' % name)
    for name, want in TOTALS.items():
        check(len(surf[name]) == want, '%s holds %d code points, EXPECTED says %d' % (name, len(surf[name]), want))
    report = []
    for name, lo, hi in BLOCKS:
        got = tuple(sum(lo <= c <= hi for c in surf[s]) for s in ('chain20', 'card16'))
        check(got == EXPECTED.get(name), '%s U+%04X..U+%04X: chain %d card16 %d, EXPECTED says %s' % (
            name, lo, hi, got[0], got[1], EXPECTED.get(name)))
        report.append('%-22s U+%04X..U+%04X  chain20/24 %5d  card16 %5d%s' % (
            name, lo, hi, got[0], got[1], '  (stock on both)' if got == (0, 0) else ''))
    if '--report' in sys.argv:
        print('chain20 and chain24 = %s, card16 = uni16' % ' -> '.join(t20))
        print('\n'.join(report))
    if failures:
        print('FAIL font coverage:\n  ' + '\n  '.join(failures))
        return 1
    print('PASS font coverage: chain20/24 (%s) %d code points, card16 %d; %d blocks as pinned; no combining or format '
          'mark, nothing outside plane 0' % (' -> '.join(t20), len(surf['chain20']), len(surf['card16']), len(BLOCKS)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
