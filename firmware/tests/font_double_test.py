#!/usr/bin/env python3
"""24 px text from the 12 px tables: what font-v1 draws at 24 px equals the 24 px tables the image stored before, glyph by
glyph and pixel by pixel.

Host only; standard library only; no device I/O. Needs TURBO_INPUTS (the pinned font zip and list).

The reference is the 24 px tables (lat24, cjk24) as they were stored in the image from TMG21 on. tools/font_tables.py
still makes them (stored24()); their C text must have the SHA-256 below, taken from src/font-v1/font_tables.inc while it
held them (tests/font_tables_test.py also compares them with fw/tmg22's file). The third one, ext24, was never in an image;
its SHA-256 is that of the table stored before the fonts were doubled at draw time.

1. The tables: every stored 24 px glyph is the 12 px glyph of the same code point with each pixel a 2 x 2 block. Both sides are read from the C text with the
decoder of tests/font_tables_test.py, not from the generator's data. For every code point 0..0xFFFF both tables must
answer with a glyph, or both with none; then the advance, the box and the offsets are compared, and every pixel of the
24 px box, lit or dark. And font_tables.inc holds no 24 px table any more, only the three font templates over the 12 px ones.
2. The code: tests/font_double_test.c, compiled with src/font-v1/font_test.c and the reference, compares the draw buffers.

Run: TURBO_INPUTS=<inputs> python3 -I tests/font_double_test.py [--tables-only]
  --tables-only   part 1 alone (nothing is compiled); the last line then says that part 2 did not run
"""
import hashlib
import os
import re
import subprocess
import sys
import tempfile

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
sys.path.insert(0, os.path.join(FW, 'tools'))
sys.path.insert(0, os.path.join(FW, 'tests'))
import font_tables as G  # noqa: E402
import font_tables_test as T  # noqa: E402  (the parser and the cmap lookup; no check of that test runs here)

INC = os.path.join(FW, 'src', 'font-v1', 'font_tables.inc')
PAIRS = (('lat12', 'lat24', 198), ('cjk12', 'cjk24', 3750), ('ext12', 'ext24', 491))
STORED_SHA256 = {   # the C text of each stored table, from its size comment to its TFT_FONT line
    'lat24': '53f75c94d844c1c6575ef496dfdd9c054e2b109567c2e7afee090f3ec3f626a7',
    'cjk24': 'e4faeda23c09bb1faba75d63830d62a6e52f24f8d73e973140f007c3d7b9d3db',
    'ext24': '789541c62d981485fc22a3685071fe6182539d25483bb8ba44a2b4691571d2f2',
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


def code(stored):
    """Part 2: build and run tests/font_double_test.c with the tree's base flags and test.py's ctest flags."""
    flags = subprocess.run([sys.executable, '-I', os.path.join(FW, 'tests', 'host_layout.py'), '--flags'],
                           capture_output=True, text=True, check=True).stdout.split()
    flags[-1] = os.path.join(FW, 'src', 'firmware_profile.h')   # --flags prints it relative to the repository
    with tempfile.TemporaryDirectory(prefix='font-double-') as tmp:
        with open(os.path.join(tmp, 'stored24.inc'), 'w', encoding='ascii') as f:
            f.write(''.join(stored.values()))
        exe = os.path.join(tmp, 'font_double')
        build = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-fsanitize=address,undefined',
                 '-fno-sanitize-recover=undefined', *flags, '-I', os.path.join(FW, 'src'), '-I', tmp,
                 os.path.join(FW, 'tests', 'font_double_test.c'), os.path.join(FW, 'src', 'font-v1', 'font_test.c'), '-o', exe]
        for step, cmd in (('build', build), ('run', [exe])):
            p = subprocess.run(cmd, capture_output=True, text=True)
            if p.returncode:
                print('FAIL 24 px doubling: the %s of font_double_test.c\n%s' % (step, (p.stdout + p.stderr)[-4000:]))
                return 1
        print(p.stdout.strip())
        return 0 if 'PASS' in p.stdout else 1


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
        small_name = name.replace('24', '12')
        if not re.search(r'static const TFTFont tft_%s_font = TFT_FONT\(&tft_%s_dsc, 24, 4, -4, 2\);' % (name, small_name), text):
            fails.append('%s: its font template over %s is missing from font_tables.inc' % (name, small_name))
        if re.search(r'\btft_%s_(?!font\b)' % name, text):
            fails.append('%s: font_tables.inc still holds a table of its own' % name)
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
    print('tables ok: all %d stored 24 px glyphs (lat24 %d, cjk24 %d, ext24 %d) are their 12 px glyphs doubled: the same '
          'code points, advance, box and offsets times two, and %d pixels compared one by one; the largest 24 px box has %d '
          'pixels' % (glyphs, PAIRS[0][2], PAIRS[1][2], PAIRS[2][2], pixels, area))
    if '--tables-only' in sys.argv[1:]:
        print('PASS 24 px doubling, the tables only; SKIP the drawing code (font_double_test.c was not compiled or run)')
        return 0
    return code(stored)


if __name__ == '__main__':
    sys.exit(main())
