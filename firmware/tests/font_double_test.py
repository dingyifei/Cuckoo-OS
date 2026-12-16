#!/usr/bin/env python3
"""24 px text from the 12 px tables: every stored 24 px glyph (lat24, cjk24) is the 12 px glyph of the same code point
(lat12, cjk12) with each pixel a 2 x 2 block, and with advance, box and offsets times two.

Host only; standard library only; no device I/O. Needs TURBO_INPUTS (the pinned font zip and list).

The reference is the 24 px tables as they were stored in the image from TMG21 on. tools/font_tables.py still makes them
(stored24()); their C text must have the SHA-256 below, taken from src/font-v1/font_tables.inc while it held them
(tests/font_tables_test.py also compares them with fw/tmg22's file). Both sides are read from the C text with the
decoder of tests/font_tables_test.py, not from the generator's data. For every code point 0..0xFFFF both tables must
answer with a glyph, or both with none; then the advance, the box and the offsets are compared, and every pixel of the
24 px box, lit or dark.

Run: TURBO_INPUTS=<inputs> python3 -I tests/font_double_test.py
"""
import hashlib
import os
import sys

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
sys.path.insert(0, os.path.join(FW, 'tools'))
sys.path.insert(0, os.path.join(FW, 'tests'))
import font_tables as G  # noqa: E402
import font_tables_test as T  # noqa: E402  (the parser and the cmap lookup; no check of that test runs here)

INC = os.path.join(FW, 'src', 'font-v1', 'font_tables.inc')
PAIRS = (('lat12', 'lat24', 198), ('cjk12', 'cjk24', 3750))
STORED_SHA256 = {   # the C text of each stored table, from its size comment to its TFT_FONT line
    'lat24': '53f75c94d844c1c6575ef496dfdd9c054e2b109567c2e7afee090f3ec3f626a7',
    'cjk24': 'e4faeda23c09bb1faba75d63830d62a6e52f24f8d73e973140f007c3d7b9d3db',
}


def record(table, gid):
    """(bitmap index, adv_w in 1/16 px, box_w, box_h, ofs_x, ofs_y) of glyph id gid."""
    w0, w1 = table['glyph'][2 * gid], table['glyph'][2 * gid + 1]
    signed = lambda b: b - 256 if b > 127 else b
    return w0 & 0xFFFFF, w0 >> 20, w1 & 0xFF, w1 >> 8 & 0xFF, signed(w1 >> 16 & 0xFF), signed(w1 >> 24)


def bit(table, index, k):
    return table['bitmap'][index + (k >> 3)] >> (7 - (k & 7)) & 1


def compare(small, big):
    """(glyphs, pixels compared, largest 24 px box area, [first differences])."""
    glyphs = pixels = area = 0
    bad = []
    for cp in range(0x10000):
        a, b = T.glyph_id(small['cmaps'], cp), T.glyph_id(big['cmaps'], cp)
        if bool(a) != bool(b):
            bad.append('U+%04X is in one table only' % cp)
        if not a or not b:
            continue
        glyphs += 1
        ia, adv, bw, bh, ox, oy = record(small, a)
        ib, adv2, bw2, bh2, ox2, oy2 = record(big, b)
        if (adv2, bw2, bh2, ox2, oy2) != (2 * adv, 2 * bw, 2 * bh, 2 * ox, 2 * oy):
            bad.append('U+%04X: advance, box or offsets are not doubled' % cp)
            continue
        if adv % 16:
            bad.append('U+%04X: the 12 px advance is not whole pixels, so rounding first and doubling then may differ' % cp)
        area = max(area, bw2 * bh2)
        for y in range(bh2):
            for x in range(bw2):
                pixels += 1
                if bit(big, ib, y * bw2 + x) != bit(small, ia, (y >> 1) * bw + (x >> 1)):
                    bad.append('U+%04X: pixel (%d, %d) differs' % (cp, x, y))
    return glyphs, pixels, area, bad


def main():
    if not os.environ.get('TURBO_INPUTS'):
        print('FAIL 24 px doubling: TURBO_INPUTS is not set')
        return 1
    G.ARGS = type('A', (), {'inputs': None})()
    fails = []
    text = open(INC, encoding='ascii').read()
    stored = G.stored24()
    for name, want in STORED_SHA256.items():
        got = hashlib.sha256(stored[name].encode('ascii')).hexdigest()
        if got != want:
            fails.append('%s: the generator makes another stored table (%s)' % (name, got))
        if T.c_block(text, name) != stored[name]:
            fails.append('%s: font_tables.inc holds another stored table than the generator makes' % name)
    small, big = T.parse_inc(text), T.parse_inc('\n'.join(stored.values()))
    glyphs = pixels = area = 0
    for a, b, count in PAIRS:
        n, p, most, bad = compare(small[a], big[b])
        if n != count:
            bad.insert(0, '%d glyphs, %d expected' % (n, count))
        if small[a]['metrics'] != (12, 2, -2, 1) or big[b]['metrics'] != (24, 4, -4, 2):
            bad.append('line metrics %s and %s' % (small[a]['metrics'], big[b]['metrics']))
        fails += ['%s -> %s: %s' % (a, b, m) for m in bad[:10]]
        glyphs, pixels, area = glyphs + n, pixels + p, max(area, most)
    fails += T.failures
    if fails:
        print('FAIL 24 px doubling:\n  ' + '\n  '.join(fails))
        return 1
    print('PASS 24 px doubling: all %d stored 24 px glyphs (lat24 %d, cjk24 %d) are their 12 px glyphs doubled: the same '
          'code points, advance, box and offsets times two, and %d pixels compared one by one; the largest 24 px box has %d '
          'pixels' % (glyphs, PAIRS[0][2], PAIRS[1][2], pixels, area))
    return 0


if __name__ == '__main__':
    sys.exit(main())
