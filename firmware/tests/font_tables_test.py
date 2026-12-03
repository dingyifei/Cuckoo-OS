#!/usr/bin/env python3
"""Font test 1 tables: the committed src/font-v1/font_tables.inc is what tools/font_tables.py makes, and every glyph in
it decodes, by stock LVGL's fmt_txt rules, to exactly the pixels of the font file.

Host only; standard library only; no device I/O. Needs TURBO_INPUTS (the pinned font zip and list; the gate exports it).
The decoder below reads the emitted C text, not the generator's data, and re-implements the lookup stock's fmt_txt code
does (decomp si/future-surveys/05b-font-firmware-fit.md finding 8, checked again for TMG21): the first cmap whose range
holds the code point answers (FORMAT0_TINY: glyph_id_start + offset; SPARSE_TINY: binary search of the u16 offsets),
glyph_dsc word 0 = bitmap_index | adv_w << 20 (1/16 px), word 1 = box_w, box_h, ofs_x, ofs_y, and a 1 bpp bitmap runs
MSB first across rows. Each decoded glyph is placed at its offsets and compared with the BDF glyph placed at its BBX
(and, for the 24 px tables, with every BDF pixel doubled). Every code point 0..0xFFFF is looked up: a glyph is found
exactly for the code points the table should hold.

Run: TURBO_INPUTS=<inputs> python3 -I tests/font_tables_test.py
"""
import os
import re
import subprocess
import sys

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
sys.path.insert(0, os.path.join(FW, 'tools'))
import font_tables as G  # noqa: E402  (inputs, BDF parsing and the code point sets; the decode below is independent)

INC = os.path.join(FW, 'src', 'font-v1', 'font_tables.inc')
RUN, SPARSE = 'RUN', 'SPARSE'
failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)
    return cond


def parse_inc(text):
    arrays = {}
    for kind, name, n, body in re.findall(r'static const (uint32_t|uint16_t) (tft_\w+)\[(\d+)\] = \{(.*?)\};', text, re.S):
        vals = [int(v, 16) if h else int(v) for h, v in re.findall(r'(0x)?([0-9a-f]+)u?,', body)]
        check(len(vals) == int(n), '%s: %d values, declared %s' % (name, len(vals), n))
        arrays[name] = vals
    tables = {}
    for name, n, body in re.findall(r'static const TFTCmap tft_(\w+)_cmaps\[(\d+)\] = \{(.*?)\};', text, re.S):
        cmaps = []
        for m in re.finditer(r'TFT_CMAP_(RUN|SPARSE)\(0x([0-9a-f]+), (\d+), (\d+)(?:, (tft_\w+), (\d+))?\),', body):
            kind, start, length, gid, lst, cnt = m.groups()
            offsets = arrays[lst] if lst else None
            if offsets is not None:
                check(len(offsets) == int(cnt), '%s: list length %s, list has %d' % (lst, cnt, len(offsets)))
            cmaps.append((kind, int(start, 16), int(length), int(gid), offsets))
        check(len(cmaps) == int(n), '%s: %d cmaps parsed, %s declared' % (name, len(cmaps), n))
        dsc = re.search(r'TFT_DSC\(tft_%s_bitmap, tft_%s_glyph, tft_%s_cmaps, (\d+)\);' % (name, name, name), text)
        font = re.search(r'TFT_FONT\(&tft_%s_dsc, (-?\d+), (-?\d+), (-?\d+), (-?\d+)\);' % name, text)
        check(dsc and int(dsc.group(1)) == len(cmaps), '%s: TFT_DSC cmap count' % name)
        check(font is not None, '%s: no TFT_FONT' % name)
        words = arrays['tft_%s_bitmap' % name]
        bitmap = b''.join(w.to_bytes(4, 'little') for w in words)
        tables[name] = dict(cmaps=cmaps, glyph=arrays['tft_%s_glyph' % name], bitmap=bitmap,
                            metrics=tuple(int(v) for v in font.groups()) if font else None)
    return tables


def glyph_id(cmaps, cp):
    for kind, start, length, gid, offsets in cmaps:
        rcp = cp - start
        if rcp < 0 or rcp >= length:
            continue
        if kind == RUN:
            return gid + rcp
        lo, hi = 0, len(offsets) - 1
        while lo <= hi:
            mid = (lo + hi) // 2
            if offsets[mid] == rcp:
                return gid + mid
            if offsets[mid] < rcp:
                lo = mid + 1
            else:
                hi = mid - 1
        return 0
    return 0


def decode(table, gid):
    """(adv_px16, pixel set {(x, y)} with y up from the baseline) of glyph id gid."""
    w0, w1 = table['glyph'][2 * gid], table['glyph'][2 * gid + 1]
    index, adv = w0 & 0xFFFFF, w0 >> 20
    bw, bh = w1 & 0xFF, w1 >> 8 & 0xFF
    ox, oy = (w1 >> 16 & 0xFF) - (256 if w1 >> 23 & 1 else 0), (w1 >> 24) - (256 if w1 >> 31 else 0)
    pixels, bit = set(), 0
    for row in range(bh):
        for col in range(bw):
            byte = table['bitmap'][index + bit // 8]
            if byte >> (7 - bit % 8) & 1:
                pixels.add((ox + col, oy + bh - 1 - row))
            bit += 1
    return adv, pixels


def bdf_pixels(glyph, scale):
    dw, (w, h, xoff, yoff), rows = glyph
    pixels = set()
    for r, bits in enumerate(rows):
        for c in range(w):
            if bits >> (w - 1 - c) & 1:
                x, y = xoff + c, yoff + h - 1 - r
                pixels |= {(scale * x + i, scale * y + j) for i in range(scale) for j in range(scale)}
    return dw * scale * 16, pixels


def main():
    if not os.environ.get('TURBO_INPUTS'):
        print('FAIL font tables: TURBO_INPUTS is not set')
        return 1
    G.ARGS = type('A', (), {'inputs': None})()
    gen = subprocess.run([sys.executable, '-I', os.path.join(FW, 'tools', 'font_tables.py'), '--check'],
                         capture_output=True, text=True)
    check(gen.returncode == 0 and 'FONT_TABLES_OK' in gen.stdout, 'font_tables.py --check: ' + (gen.stdout + gen.stderr).strip())
    members, _, hanzi = G.load_inputs(G.inputs_dir())
    lat, _ = G.parse_bdf(members['fusion-pixel-12px-monospaced-latin.bdf'])
    zh, _ = G.parse_bdf(members['fusion-pixel-12px-monospaced-zh_hans.bdf'])
    text = open(INC, encoding='ascii').read()
    tables = parse_inc(text)
    check(sorted(tables) == ['cjk12', 'cjk24', 'lat12', 'lat24'], 'tables: %s' % sorted(tables))
    lat_set = set(range(0x20, 0x7F)) | (set(range(0xA0, 0x100)) - {0xAD}) | set(G.LAT_PUNCT)
    row1 = {ord(bytes([0xA1, b]).decode('gb2312')) for b in range(0xA1, 0xFF)}
    target = set(hanzi) | set(range(0x20, 0x7F)) | row1 | set(range(0xFF01, 0xFF5F))
    target |= {c for c in range(0x21, 0x7F) if not chr(c).isalnum()}
    cjk_set = {c for c in target if c in zh}
    check(len(lat_set) == 198 and len(target) == 3781 and len(cjk_set) == 3750, 'set sizes %d %d %d' % (len(lat_set), len(target), len(cjk_set)))
    want = {'lat12': (lat, lat_set, 1), 'lat24': (lat, lat_set, 2), 'cjk12': (zh, cjk_set, 1), 'cjk24': (zh, cjk_set, 2)}
    glyphs = 0
    for name, (font, cps, scale) in want.items():
        t = tables.get(name)
        if not check(t is not None, 'missing table ' + name):
            continue
        check(t['metrics'] == (12 * scale, 2 * scale, -2 * scale, scale), '%s metrics %s' % (name, t['metrics']))
        check(t['glyph'][:2] == [0, 0], '%s: glyph id 0 is not reserved' % name)
        prev_end = -1
        for kind, start, length, gid, offsets in t['cmaps']:
            check(start > prev_end and 0 < length < 0x10000, '%s: cmap U+%04X overlaps or is out of range' % (name, start))
            if offsets is not None:
                check(offsets == sorted(set(offsets)) and offsets[0] == 0 and offsets[-1] == length - 1,
                      '%s: cmap U+%04X list is not sorted or does not span its range' % (name, start))
            prev_end = start + length - 1
        found = set()
        for cp in range(0x10000):
            gid = glyph_id(t['cmaps'], cp)
            if gid:
                found.add(cp)
                adv, pixels = decode(t, gid)
                want_adv, want_pixels = bdf_pixels(font[cp], scale)
                check(adv == want_adv, '%s U+%04X advance %d, font %d' % (name, cp, adv, want_adv))
                check(pixels == want_pixels, '%s U+%04X pixels differ from the font' % (name, cp))
                glyphs += 1
        check(found == cps, '%s: %d code points found, %d expected (extra %s, missing %s)' % (
            name, len(found), len(cps), sorted(found - cps)[:5], sorted(cps - found)[:5]))
        check(len(t['glyph']) == 2 * (len(cps) + 1), '%s: glyph_dsc has %d entries for %d glyphs' % (name, len(t['glyph']) // 2, len(cps)))
    check('TFT_NOTICE("Fusion Pixel Font 12px Mono 2026.11.10, Copyright (c) 2022, TakWolf' in text, 'in-image notice missing')
    check('SIL Open Font License, Version 1.1' in text, 'licence name missing')
    lic = os.path.join(FW, 'src', 'font-v1', 'LICENSES')
    check(sorted(os.listdir(lic)) == sorted(c for c, _ in G.LICENSES.values()), 'LICENSES/ is not exactly the four licence texts')
    if failures:
        print('FAIL font tables:\n  ' + '\n  '.join(failures[:40]) + ('\n  ...' if len(failures) > 40 else ''))
        return 1
    print('PASS font tables: font_tables.inc equals the regeneration; %d glyphs in 4 tables decode by fmt_txt rules to '
          'the font file pixels (24 px doubled), with BDF advances; every code point 0..0xFFFF finds a glyph exactly '
          'when its table should hold it; notice and 4 licence texts present' % glyphs)
    return 0


if __name__ == '__main__':
    sys.exit(main())
