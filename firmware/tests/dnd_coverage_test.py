"""TMG25: every character of stock's Do Not Disturb overlay text in English and Simplified Chinese is in our 24 px pixel
tables, and what the overlay's per-label font rule does in each of stock's eleven languages. Offline, read only.

  python3 -I firmware/tests/dnd_coverage_test.py --stock <stock ZIP>

The overlay keeps stock's own words (owner decision 9 of 2026-12-14) and draws a label in the 24 px default-chain font
(our 12 px glyphs doubled) only when every code point of its text is in our tables (src/dnd-v1/dnd_overlay.c through
font-v1 tft_text_covered); any other label keeps stock's font. This test reads stock's text from the stock AP at run
time and prints no text: per language only the label results and the missing code points (U+XXXX).

How the text is found (no stock address or vendor text is written here):
  - the six i18n keys are NUL-terminated strings of the start-up copy (the .data copy descriptor of
    tools/rebase_apply.py), each named by its SHA-256 and length; each must occur once, and each key's runtime address must
    be a literal word of the overlay's page builders, in the 1 KB of code before 'Call site dnd_refresh_ensure'
    (build-inputs.json), where the two page builders' literal pools sit;
  - the language tables are found from stock's own registration: a literal pool of {table, language code} pairs (the
    code a string such as en-US); the run of such pairs must be exactly one, with eleven distinct codes. A table's extent
    is the distance to the next table start (the last one takes the smallest such distance); each key must occur exactly
    once in each table as an 8-byte {key, value} entry;
  - our code points are the cmaps of the lat12 and cjk12 tables in src/font-v1/font_tables.inc, which the first two fonts the
    24 px default-chain node holds ahead of stock use (font_test.c install; they draw every glyph and advance doubled),
    decoded from the C text. The third font there, ext24 (fonts(3): Latin Extended, Greek, Cyrillic), is left out on purpose:
    with it all six Polish labels would be ours too, and whether Polish joins dnd_covered below is not decided.
English (en-US) and Simplified Chinese (zh-CN) must have no missing code point; every other language is reported.

The covered-language rule (owner ruling of 2026-12-14): the restyle applies only in the languages of dnd_covered in
src/dnd-v1/dnd_overlay.c. That list, read from the C text, must be exactly the languages whose six labels are all in our
tables (today en-US, zh-CN, es-ES, fr-FR and it-IT), each one of stock's eleven codes. So the per-label rule above never
gives stock's font in a language where the overlay is ours; in every other language the overlay is stock's.

The wrap check: in each covered language every label, laid out from the advance widths of font_tables.inc at stock's
label width (444 px), takes at most DND_LINES_MAX lines (src/dnd-v1/dnd_overlay.h), the two that fit band B. The wrap is
LVGL's word wrap: a break after a space or one of its default break characters, or next to a CJK character, and by
characters only inside a word wider than the line. A space at the end of a line counts as width, so the count is never
too small."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import struct
import sys
import zipfile

FW = Path(__file__).resolve().parents[1]


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# The overlay's six labels in dnd_overlay.c's order, each with its i18n key string's SHA-256 and length.
KEYS = (
    ('on', '082bf428315e474ece60a7e47d909c54a9d77f53742dafccd35e1ddf9a877517', 25),
    ('wake', '8bf8deaad1dfd4a9cfbc07cc26838b8cb62e3004868664c226ffb50013adbc3d', 28),
    ('phone', 'b7d58294429fabda59c6ec9de31693deb010187b0ab17172aebaa8a2c57aed68', 29),
    ('hold', '9e976e330c442febdc87573622a064ed57ece0cf5adc32744278b338b6e9ad94', 31),
    ('remote', 'e3d617a09ee0d8fb8f974226cfc719947e620e2805b37504bab32f6e62e48969', 30),
    ('off', 'def64b703adec7de1f53258a0da8dc1627d1d2ef61ade673f4340a2d5e312382', 25),
)
MUST_COVER = ('en-US', 'zh-CN')
LANGUAGES = 11
POOL_WINDOW = 1024        # bytes of code before the ensure site that hold the page builders' literal pools
LABEL_W = 444             # stock's label width, kept by the overlay (src/dnd-v1/dnd_overlay.h)
BREAK_CHARS = ' ,.;:-_)]}'   # LVGL's default LV_TXT_BREAK_CHARS
TEXT_MAX = 512            # font-v1 TFT_TEXT_MAX: a longer text keeps stock's font
CODE = re.compile(rb'[a-z]{2}-[A-Z]{2}')


def our_code_points():
    """The code points of the two 24 px fonts with their advance widths in px: the lat12 and cjk12 tables their templates
    name (font_tables.inc), the advance doubled as font_test.c tft_glyph_dsc_x2 does. The tables are read as LVGL's tiny
    cmaps define them: a RUN cmap holds its whole range, a SPARSE cmap range_start plus each offset of its unicode list;
    the glyph of each is glyph_id_start plus its place there, and a glyph's first word holds the advance (1/16 px) in its
    top 12 bits."""
    text = (FW / 'src' / 'font-v1' / 'font_tables.inc').read_text()
    lists = {m.group(1): [int(x, 0) for x in re.findall(r'0x[0-9a-fA-F]+|\d+', m.group(3))]
             for m in re.finditer(r'static const uint16_t (tft_\w+)\[(\d+)\] = \{([^}]*)\};', text)}
    points = {}
    for font, table in (('lat24', 'lat12'), ('cjk24', 'cjk12')):
        assert re.search(r'TFTFont tft_%s_font = TFT_FONT\(&tft_%s_dsc, 24,' % (font, table), text), 'font_tables.inc: no %s template' % font
        m = re.search(r'static const TFTCmap tft_%s_cmaps\[(\d+)\] = \{(.*?)\n\};' % table, text, re.S)
        assert m, 'font_tables.inc: no %s cmaps' % table
        g = re.search(r'static const uint32_t tft_%s_glyph\[(\d+)\] = \{(.*?)\};' % table, text, re.S)
        assert g, 'font_tables.inc: no %s glyphs' % table
        words = [int(x) for x in re.findall(r'(\d+)u', g.group(2))]
        assert len(words) == int(g.group(1)), 'font_tables.inc: %s glyph count' % table
        got, rows = {}, 0
        for kind, args in re.findall(r'TFT_CMAP_(RUN|SPARSE)\(([^)]*)\)', m.group(2)):
            a = [x.strip() for x in args.split(',')]
            start, length, gid = int(a[0], 0), int(a[1], 0), int(a[2], 0)
            if kind == 'RUN':
                points_here = range(start, start + length)
            else:
                offsets = lists[a[3]]
                assert len(offsets) == int(a[4], 0) and all(o < length for o in offsets), 'font_tables.inc: %s list' % a[3]
                points_here = [start + o for o in offsets]
            for k, c in enumerate(points_here):
                advance = words[2 * (gid + k)] >> 20
                assert advance and advance % 16 == 0, 'font_tables.inc: %s U+%04X advance' % (table, c)
                got[c] = 2 * (advance // 16)
            rows += 1
        assert rows == int(m.group(1)), 'font_tables.inc: %s cmap count' % table
        points[font] = got
    return points


def is_cjk(ch):
    c = ord(ch)
    return 0x2e80 <= c <= 0x30ff or 0x3400 <= c <= 0x4dbf or 0x4e00 <= c <= 0x9fff or 0xff00 <= c <= 0xffef


def wrapped_lines(text, advance, width):
    """The lines text takes at width px (the wrap rule of the module comment)."""
    lines = 0
    for part in text.split('\n'):
        pieces, cur = [], ''
        for i, ch in enumerate(part):
            cur += ch
            if ch in BREAK_CHARS or is_cjk(ch) or (i + 1 < len(part) and is_cjk(part[i + 1])):
                pieces.append(cur)
                cur = ''
        pieces.append(cur)
        lines += 1
        x = 0
        for piece in pieces:
            w = sum(advance[ord(ch)] for ch in piece)
            if x and x + w > width:
                lines += 1
                x = 0
            if w <= width:
                x += w
                continue
            for ch in piece:
                if x + advance[ord(ch)] > width:
                    lines += 1
                    x = 0
                x += advance[ord(ch)]
    return lines


def lines_max():
    """DND_LINES_MAX of src/dnd-v1/dnd_overlay.h."""
    m = re.findall(r'#define DND_LINES_MAX (\d+)', (FW / 'src' / 'dnd-v1' / 'dnd_overlay.h').read_text())
    if len(m) != 1:
        raise SystemExit('FAIL dnd coverage: DND_LINES_MAX not found once in dnd_overlay.h')
    return int(m[0])


def covered_list():
    """The language codes of dnd_covered in src/dnd-v1/dnd_overlay.c, in their order."""
    src = (FW / 'src' / 'dnd-v1' / 'dnd_overlay.c').read_text()
    m = re.findall(r'static const char dnd_covered\[\]\[\d+\] = \{([^}]*)\};', src)
    if len(m) != 1:
        raise SystemExit('FAIL dnd coverage: dnd_covered not found once in dnd_overlay.c')
    return re.findall(r'"([^"]*)"', m[0])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--stock', type=Path, required=True, help='the stock ZIP of the tree (build.py --show stock-zip)')
    args = parser.parse_args()
    build = load(FW / 'build.py', 'dnd_coverage_build')
    rebase = load(FW / 'tools' / 'rebase_apply.py', 'dnd_coverage_rebase')
    spec = json.loads((FW / 'build-inputs.json').read_text())
    ap = zipfile.ZipFile(args.stock).read('nuttx_ap.bin')
    fails = []
    if hashlib.sha256(ap).hexdigest() != spec['stockAP']:
        raise SystemExit('FAIL dnd coverage: the stock AP is not build-inputs.json stockAP')
    flash = build.FLASH
    src, end, dst = struct.unpack_from('<3I', ap, rebase.DATA_DESCRIPTOR)
    lo, hi = src - flash, end - flash            # the start-up copy in the file

    def runtime(off):
        return dst + off - lo

    def file_of(addr):
        return lo + addr - dst if dst <= addr < dst + (hi - lo) else None

    def cstr(addr):
        o = file_of(addr)
        return None if o is None else ap[o:ap.index(b'\0', o)]

    # 1. the six keys, by hash, and their literal words in the page builders before the ensure site
    keys = {}
    for name, digest, n in KEYS:
        hits = [m.start() + 1 for m in re.finditer(b'\x00[^\x00]{%d}(?=\x00)' % n, ap[lo - 1:hi]) if
                hashlib.sha256(ap[lo + m.start():lo + m.start() + n]).hexdigest() == digest]
        if len(hits) != 1:
            fails.append('key %s: %d copies in the start-up data, need 1' % (name, len(hits)))
            continue
        keys[name] = runtime(lo + hits[0] - 1)
    site = [int(e['address'], 16) for e in spec['edits'] if e['role'] == 'Call site dnd_refresh_ensure']
    if len(site) != 1:
        raise SystemExit('FAIL dnd coverage: build-inputs.json has %d edits Call site dnd_refresh_ensure' % len(site))
    start = (site[0] - flash - POOL_WINDOW) & ~3
    for name, addr in keys.items():
        n = sum(1 for i in range(start, site[0] - flash, 4) if struct.unpack_from('<I', ap, i)[0] == addr)
        if n != 1:
            fails.append('key %s: %d literal words in the %d bytes before the ensure site, need 1' % (name, n, POOL_WINDOW))

    # 2. stock's registration of its language tables: one run of {table, code} pairs
    def pair_at(i):
        t, c = struct.unpack_from('<II', ap, i)
        s = cstr(c)
        return (t, s.decode()) if file_of(t) is not None and s is not None and CODE.fullmatch(s) else None

    runs, i = [], 0
    while i + 8 <= len(ap):
        p = pair_at(i)
        if not p:
            i += 4
            continue
        run = []
        while i + 8 <= len(ap) and pair_at(i):
            run.append(pair_at(i))
            i += 8
        if len(run) >= 4:
            runs.append(run)
    # A run counts when every table pointer holds the "on" key as an entry key within one table stride (other runs of
    # {pointer, code} pairs, such as a short one of four, are other lookups).
    def holds_key(run):
        stride = min((b - a for a, b in zip(sorted(t for t, _ in run), sorted(t for t, _ in run)[1:])), default=0)
        return stride > 0 and all(any(struct.unpack_from('<I', ap, file_of(t) + k)[0] == keys.get('on')
                                      for k in range(0, stride, 8)) for t, _ in run)
    found = [r for r in runs if len(r) == LANGUAGES and len({c for _, c in r}) == LANGUAGES and holds_key(r)]
    if len(found) != 1:
        raise SystemExit('FAIL dnd coverage: %d runs of {table, code} pairs (%s), need exactly one of %d distinct codes '
                         'whose tables hold the keys' % (len(runs), [len(r) for r in runs], LANGUAGES))
    tables = dict((c, t) for t, c in found[0])
    starts = sorted(tables.values())
    strides = [b - a for a, b in zip(starts, starts[1:])]
    extent = {t: (strides[k] if k < len(strides) else min(strides)) for k, t in enumerate(starts)}

    # 3. each language's six values, and the overlay's rule on them
    ours = our_code_points()
    union = {**ours['cjk24'], **ours['lat24']}   # lat24 is first in the font chain
    results, missing_all, lines = {}, {}, {}
    for code in sorted(tables, key=lambda c: (c not in MUST_COVER, c)):
        t = tables[code]
        base = file_of(t)
        entries = [struct.unpack_from('<II', ap, base + k) for k in range(0, extent[t], 8)]
        row, missing = [], set()
        for name, _, _ in KEYS:
            vals = [v for k, v in entries if k == keys.get(name)]
            if len(vals) != 1:
                fails.append('%s: key %s has %d entries in its table, need 1' % (code, name, len(vals)))
                row.append('?')
                continue
            raw = cstr(vals[0])
            text = raw.decode('utf-8')   # a decode error fails the test: the rule needs well-formed text
            miss = {ord(ch) for ch in text if ord(ch) not in union and ch != '\n'}
            covered = bool(text) and len(raw) <= TEXT_MAX and not miss
            row.append('P' if covered else 's')
            if covered:
                lines.setdefault(code, {})[name] = wrapped_lines(text, union, LABEL_W)
            missing |= miss
        results[code] = ''.join(row)
        missing_all[code] = sorted(missing)
        if code in MUST_COVER and missing:
            fails.append('%s: %d code points not in our tables: %s' % (code, len(missing), ' '.join('U+%04X' % c for c in sorted(missing))))
    print('labels in order: ' + ' '.join(n for n, _, _ in KEYS) + '; P = our 24 px pixel font, s = stock font')
    for code in results:
        m = missing_all[code]
        print('  %-5s %s  missing %d%s' % (code, results[code], len(m), (': ' + ' '.join('U+%04X' % c for c in m)) if m else ''))
    full = sorted(c for c, r in results.items() if r == 'P' * len(KEYS))
    listed = covered_list()
    if sorted(listed) != full or len(set(listed)) != len(listed) or not set(listed) <= set(tables):
        fails.append("dnd_overlay.c dnd_covered %s is not exactly the fully covered languages %s" % (listed, full))
    most = lines_max()
    for code in listed:
        n = lines.get(code, {})
        print('  %-5s lines at %d px: %s' % (code, LABEL_W, ' '.join('%s %d' % (k, n[k]) for k, _, _ in KEYS if k in n)))
        fails += ['%s: label %s takes %d lines at %d px, more than DND_LINES_MAX %d' % (code, k, v, LABEL_W, most)
                  for k, v in n.items() if v > most]
    if fails:
        for f in fails:
            print('FAIL ' + f)
        return 1
    print('PASS dnd coverage: six keys found by hash and as literal words of the page builders, %d language tables from '
          "stock's registration pool, our 24 px fonts lat24 + cjk24 with %d + %d code points; en-US %s and zh-CN %s: every label in our "
          'font; %d of %d languages fully ours' % (
              LANGUAGES, len(ours['lat24']), len(ours['cjk24']), results['en-US'], results['zh-CN'],
              sum(1 for r in results.values() if r == 'P' * len(KEYS)), LANGUAGES) +
          '; dnd_overlay.c restyles exactly those: %s' % ', '.join(listed) +
          '; each of their labels wraps to at most %d lines at %d px' % (most, LABEL_W))
    return 0


if __name__ == '__main__':
    sys.exit(main())
