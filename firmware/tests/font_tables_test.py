#!/usr/bin/env python3
"""Font test 1 tables: the committed src/font-v1/font_tables.inc is what tools/font_tables.py makes, and every glyph in
it decodes, by stock LVGL's fmt_txt rules, to exactly the pixels of the font file.

Host only; standard library only; no device I/O. Needs TURBO_INPUTS (the pinned font zip and list; the gate exports it).
The decoder below reads the emitted C text, not the generator's data, and re-implements the lookup stock's fmt_txt code
does: the first cmap whose range
holds the code point answers (FORMAT0_TINY: glyph_id_start + offset; SPARSE_TINY: binary search of the u16 offsets),
glyph_dsc word 0 = bitmap_index | adv_w << 20 (1/16 px), word 1 = box_w, box_h, ofs_x, ofs_y, and a 1 bpp bitmap runs
MSB first across rows. Each decoded glyph is placed at its offsets and compared with the BDF glyph placed at its BBX
(and, for the 24 px reference tables, with every BDF pixel doubled; for the clock table, every pixel six times).
text24: font_tables.inc holds the 12 px tables only; the 24 px fonts double them when they draw (src/font-v1/font_test.c).
The 24 px tables the image stored before are the generator's stored24(), the reference tests/font_double_test.py compares
the drawing with; here they are decoded and compared with the font file and fw/tmg22 as before. Every code point
0..0xFFFF is looked up: a glyph is found exactly for the code points the table should hold.

The board icons (assets/fonts/pixel-icons.txt, read here by a parser of its own) round-trip: each U+E000 + i glyph of
tbi24 decodes back to the i-th 12x12 grid of the file with every pixel a uniform 2x2 block; tb_icons.h names each code
point. The clock table's digits and colon equal the decoded lat12 glyphs with every
pixel six times, except the zero: clock-digits.txt's zero-plain (read here by the same parser) in the
font zero's box, six times. The marks follow the icons (U+E02E..U+E033, each its grid doubled, top row
at the top of the line; in tbi24 since TMG23), and the ico48 table holds the 46 icons four times; both are decoded here.
The pixel clock tables at 2x, 4x and 8x (clk24, clk48, clk96) are the lat12 digits and colon n times, with the
plain zero exactly when CLOCK_PLAIN_ZERO is on, as clk72 (every pixel clock table is checked against it, clk72 too); the
segment and dot-matrix tables equal clock-tables.txt glyph by glyph, with advances. The Latin and CJK records of lat12,
lat24, cjk12 and cjk24 equal digests taken of the tables made before the general N x N expand replaced the fixed
doubling (glyph_dsc words, bitmap bytes and cmaps up to the last font glyph).

ext12 (Latin Extended-A and -B, Greek and Cyrillic from the latin file, from the zh_hans one 77 single characters by name and 375 hanzi of GB2312 level 1, and 15 signs of
pixel-signs.txt, read here by the icons' parser) decodes like lat12. The shim puts it third
in the default chains, so tft_stock_value has pinned text too. Its 24 px form was never in an image: ext24 is only a reference.

TMG23 (R1, board off = TMG22): lat12 and cjk12, the tables the shim installs in the default chains at every boot, and the
24 px reference are byte for byte those of the tag fw/tmg22: their emitted C text equals the text of the tag's font_tables.inc
(read with git show, never retyped), and their full digest (every glyph record, the whole bitmap, every cmap, the metrics)
equals the digest of the tag's tables. No table but tbi24 and ico48 holds a code point of U+E000..U+F8FF.
Nothing the board adds to the font system runs at boot (source check, boot_path_check): in the font module's boot path the
bitmap callback and the board label's font request have fw/tmg22's text, and the shim, install with its two helpers,
tft_is_ours and tft_stock_value, which differ from the tag, have the text pinned here; the board's font
constructors and their templates are named only in font_test.c and the board tree; and the 24 px icon font is made only by
tb_icon_label, after its update-mode return, under a cursor that only fill() makes in build mode (board.c).

Run: TURBO_INPUTS=<inputs> python3 -I tests/font_tables_test.py
"""
import hashlib
import os
import re
import subprocess
import sys

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
sys.path.insert(0, os.path.join(FW, 'tools'))
import font_tables as G  # noqa: E402  (inputs, BDF parsing and the code point sets; the decode below is independent)

INC = os.path.join(FW, 'src', 'font-v1', 'font_tables.inc')
ICONS_H = os.path.join(FW, 'src', 'board-emu-v2', 'tb_icons.h')
ICONS_TXT = os.path.join(FW, 'assets', 'fonts', 'pixel-icons.txt')
CLOCK_TXT = os.path.join(FW, 'assets', 'fonts', 'clock-digits.txt')
SIGNS_TXT = os.path.join(FW, 'assets', 'fonts', 'pixel-signs.txt')
CLOCK_TABLES_TXT = os.path.join(FW, 'assets', 'fonts', 'clock-tables.txt')
TMG22_TAG = 'fw/tmg22'
# the build commit RELEASE.md names for fw/tmg22 (git rev-parse fw/tmg22^{commit}). R1 reads this commit, not
# the tag, so a moved or re-created local tag cannot change the baseline; tag_pin_check() fails if the tag points elsewhere
TMG22_COMMIT = '3774e9893c9783be3ec4e74579c29cf7e583958e'
TMG22_INC = 'firmware/src/font-v1/font_tables.inc'
CHAIN = ('lat12', 'cjk12')   # the tables behind the 20 px and the 24 px default chains (text24: the 24 px one doubles them)
STORED24 = ('lat24', 'cjk24', 'ext24')   # the first two: the 24 px tables the image stored through TMG26; font_tables.py stored24() makes them, the
# reference of tests/font_double_test.py for what is drawn at 24 px. Not in font_tables.inc any more.
MARKS = ('chev-left', 'chev-right', 'edge-left', 'edge-right', 'chev-up', 'layer-bar')   # the last two: the second layer's
PIXEL_CLOCKS = {'clk24': 2, 'clk48': 4, 'clk72': 6, 'clk96': 8}   # every pixel clock table
DRAWN = {'seg34': ('segment', 'M'), 'seg51': ('segment', 'L'), 'seg68': ('segment', 'XL'),
         'dot28': ('dots', 'M'), 'dot49': ('dots', 'L'), 'dot63': ('dots', 'XL')}
# (font glyphs, font cmaps) -> digest of those records, taken from the font_tables.inc of commit 7e67105 (before the
# general expand and before the icons); see font_digest.
PRE_EXPAND = {
    'lat12': (198, 4, 'a13512e8514f81b5c830625e1bc3ac69efd2923e0b30f74ed90936d38f3d3b94'),
    'lat24': (198, 4, '3c97fcb981c6bec55a66c547965d70c2b702af924311debf95e5e99335b8a8c3'),
    'cjk12': (3750, 10, '3505a316d407a5d7cb35a6c53f01f9f26da4f1b8e98fffc982bc93eabc7e4b1e'),
    'cjk24': (3750, 10, 'eac0b175de1e17243284b54af174c71f6780fc35e76cfc548e45c2d0af0aa2b6'),
}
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


def font_digest(table, n, ncmaps):
    """SHA-256 of glyph_dsc entries 0..n, the bitmap bytes up to the end of glyph n, and the first ncmaps cmaps."""
    w0, w1 = table['glyph'][2 * n], table['glyph'][2 * n + 1]
    end = (w0 & 0xFFFFF) + ((w1 & 0xFF) * (w1 >> 8 & 0xFF) + 7) // 8
    rec = (table['glyph'][:2 * (n + 1)], table['bitmap'][:end].hex(), [tuple(c) for c in table['cmaps'][:ncmaps]])
    return hashlib.sha256(repr(rec).encode()).hexdigest()


def read_icons():
    """[(name, 12 strings of 12 '.'/'#')] of the 12x12 icons in file order."""
    lines, out = open(ICONS_TXT, encoding='ascii').read().splitlines(), []
    for i, line in enumerate(lines):
        m = re.match(r'icon (\S+) (\d+)x(\d+)$', line)
        if m and (m.group(2), m.group(3)) == ('12', '12'):
            out.append((m.group(1), lines[i + 1:i + 13]))
    return out


def read_grid(path, name):
    """(w, h, [rows of '.'/'#']) of the grid `name` in a text-grid file."""
    lines = open(path, encoding='ascii').read().splitlines()
    for i, line in enumerate(lines):
        m = re.match(r'icon (\S+) (\d+)x(\d+)$', line)
        if m and m.group(1) == name:
            w, h = int(m.group(2)), int(m.group(3))
            return w, h, lines[i + 1:i + 1 + h]
    return None


def grid_of(pixels, scale):
    """The 12x12 grid of a decoded icon (cell x 0..11, row 0 at y 9 above the baseline), or None if a cell is not a
    uniform scale x scale block or a pixel lies outside the cell."""
    rows = []
    for r in range(12):
        row = ''
        for c in range(12):
            block = {(scale * c + i, scale * (9 - r) + j) in pixels for i in range(scale) for j in range(scale)}
            if len(block) != 1:
                return None
            row += '#' if block.pop() else '.'
        rows.append(row)
    inside = {(scale * c + i, scale * (9 - r) + j) for r in range(12) for c in range(12)
              for i in range(scale) for j in range(scale)}
    return rows if pixels <= inside else None


def bdf_pixels(glyph, scale):
    dw, (w, h, xoff, yoff), rows = glyph
    pixels = set()
    for r, bits in enumerate(rows):
        for c in range(w):
            if bits >> (w - 1 - c) & 1:
                x, y = xoff + c, yoff + h - 1 - r
                pixels |= {(scale * x + i, scale * y + j) for i in range(scale) for j in range(scale)}
    return dw * scale * 16, pixels


def read_plain_zero():
    """The zero-plain grid of clock-digits.txt as a pixel set at 1x, its rows from 7 above the baseline down to 0 (the font
    zero's box: 5x8 at offsets (0, 0), checked against the decoded lat12 zero below)."""
    lines = open(CLOCK_TXT, encoding='ascii').read().splitlines()
    i = lines.index('icon zero-plain 5x8')
    rows = lines[i + 1:i + 9]
    return {(c, 7 - r) for r in range(8) for c in range(5) if rows[r][c] == '#'}


def read_drawn():
    """{(style, size): {code point: (advance px, pixel set)}} from clock-tables.txt, each box standing on the baseline."""
    out, lines, i = {}, open(CLOCK_TABLES_TXT, encoding='ascii').read().splitlines(), 0
    while i < len(lines):
        m = re.match(r'glyph (\w+)-(\w+)-(\w+) (\d+)x(\d+) adv (\d+)$', lines[i])
        i += 1
        if not m:
            continue
        style, size, ch, w, h, adv = m.group(1), m.group(2), m.group(3), int(m.group(4)), int(m.group(5)), int(m.group(6))
        rows = lines[i:i + h]
        i += h
        cp = ord(':') if ch == 'colon' else ord(ch)
        out.setdefault((style, size), {})[cp] = (adv, {(c, h - 1 - r) for r in range(h) for c in range(w) if rows[r][c] == '#'})
    return out


def full_digest(table):
    """SHA-256 of a whole table: every glyph_dsc word, the whole bitmap, every cmap and the TFT_FONT metrics."""
    rec = (table['glyph'], table['bitmap'].hex(), [tuple(c) for c in table['cmaps']], table['metrics'])
    return hashlib.sha256(repr(rec).encode()).hexdigest()


def c_block(text, name):
    """The emitted C text of one table: from its size comment to its TFT_FONT line."""
    m = re.search(r'\n/\* %s: .*?static const TFTFont tft_%s_font[^\n]*\n' % (name, name), text, re.S)
    return m.group(0) if m else None


BOOT_PATH = ('tft_glyph_bitmap', 'tft_board_font')   # fw/tmg22's text
BOOT_PATH_TEXT24 = {   # changed by text24 (the 24 px pair's doubling callbacks), the text size and ext12: SHA-256 of their text, so that
    # any later change of the boot path is made here too
    'tft_is_ours': '7a0c3c0236db5812f0b467b5669220d1c0a821e281dab0faa9933a3f565b2aa7',
    'tft_stock_value': '20f821d2d4a09a76a65146bbc503cbb6623bdb0ad3dc4ea65845d44d40269ece',
    'tft_slot': '889419e65619ea864b7bc0d9a1b133cc24c0c9003a61d8142aa8cacef73938fc',
    'tft_make': '3f2f1c5899b94abb69e05c6915d417f1eb979d0e196adfcf883936601b6011bc',
    'install': 'a0c5ad82ba4b9c3f4c5a9f878315d04171d0fa08fee277e50c75fe4d4d7ec2ac',
    'tft_preload_shim': 'c791eac40a18326ba9d70e393984968d8e52dec151436d01386e2026afdd72e5',
}
BOARD_FONTS = ('tft_icon24_font_new', 'tft_icon48_font_new', 'tft_digit_font_new', 'tft_clock_font_new', 'tft_tbi24_font',
               'tft_ico48_font', 'tft_clk24_font', 'tft_clk48_font', 'tft_clk72_font', 'tft_clk96_font', 'tft_seg34_font',
               'tft_seg51_font', 'tft_seg68_font', 'tft_dot28_font', 'tft_dot49_font', 'tft_dot63_font')


def c_function(text, name):
    """The text of a top-level C function: its signature line (brace on it or on the next line) through the first '}' at
    column 0."""
    m = re.search(r'^[^\n;]*\b%s\([^\n;]*\)\s*\{\n.*?^\}\n' % re.escape(name), text, re.S | re.M)
    return m.group(0) if m else None


def boot_path_check():
    """R1, nothing of the board's at boot: see the module docstring. Returns the number of source files scanned, or None."""
    src = os.path.join(FW, 'src')
    rel = 'firmware/src/font-v1/font_test.c'
    cur = open(os.path.join(src, 'font-v1', 'font_test.c'), encoding='utf-8').read()
    for fn, want in BOOT_PATH_TEXT24.items():
        got = hashlib.sha256((c_function(cur, fn) or '').encode()).hexdigest()
        check(got == want, 'font_test.c %s is not the reviewed text (%s)' % (fn, got))
    git = subprocess.run(['git', '-C', FW, 'show', '%s:%s' % (TMG22_COMMIT, rel)], capture_output=True, text=True)
    if git.returncode == 0:
        for fn in BOOT_PATH:
            a, b = c_function(cur, fn), c_function(git.stdout, fn)
            check(a is not None and a == b, 'font_test.c %s differs from %s (the boot path must stay TMG22\'s)' % (fn, TMG22_TAG))
    files = 0
    for dirpath, _, names in os.walk(src):
        for n in names:
            if not n.endswith(('.c', '.h', '.inc', '.S')):
                continue
            path = os.path.join(dirpath, n)
            r = os.path.relpath(path, src).replace(os.sep, '/')
            text = open(path, encoding='utf-8', errors='replace').read()
            files += 1
            for name in BOARD_FONTS:
                if re.search(r'\b%s\b' % name, text):
                    check(r.startswith('board-emu-v2/') or r in ('font-v1/font_test.c', 'font-v1/font_test.h', 'font-v1/font_tables.inc'),
                          '%s names %s (a board font outside the board tree)' % (r, name))
            if r.startswith('board-emu-v2/') and r != 'board-emu-v2/tb_clock.c':
                check(not re.search(r'\btft_icon24_font_new\s*\(', text), '%s calls tft_icon24_font_new (only tb_icon_label may)' % r)
    clock = open(os.path.join(src, 'board-emu-v2', 'tb_clock.c'), encoding='utf-8').read()
    body = c_function(clock, 'tb_icon_label') or ''
    check(clock.count('tft_icon24_font_new(') == 1 and 'tft_icon24_font_new(' in body
          and 0 <= body.find('if(c->update)return') < body.find('tft_icon24_font_new('),
          'tb_clock.c: tft_icon24_font_new must be called once, in tb_icon_label, after its update-mode return')
    # Every TBCur initialiser in every board source, spacing and spelling tolerant. A cursor whose third
    # field (update) is false or 0 is a build-mode cursor, and the only one must be fill()'s in board.c. A statement that
    # sets update to false or 0 outside an initialiser would make a build cursor too, so none may exist.
    board = open(os.path.join(src, 'board-emu-v2', 'board.c'), encoding='utf-8').read()
    fill = c_function(board, 'fill') or ''
    builds, setters = [], []
    bdir = os.path.join(src, 'board-emu-v2')
    for n in sorted(os.listdir(bdir)):
        if not n.endswith(('.c', '.h', '.inc')):
            continue
        text = re.sub(r'/\*.*?\*/', '', open(os.path.join(bdir, n), encoding='utf-8', errors='replace').read(), flags=re.S)
        for m in re.finditer(r'(?:TBCur\s+\w+\s*=\s*|\(\s*TBCur\s*\)\s*)\{([^{}]*)\}', text):
            fields = [f.strip() for f in m.group(1).split(',')]
            if len(fields) < 3:
                check(False, 'board-emu-v2/%s: a TBCur initialiser with fewer than three fields: %s' % (n, m.group(0)))
                continue
            if any(f.startswith('.') for f in fields):
                upd = next((f.split('=', 1)[1].strip() for f in fields if re.match(r'\.update\s*=', f)), '0')
            else:
                upd = fields[2]
            if upd in ('false', '0'):
                builds.append((n, m.group(0)))
        for m in re.finditer(r'(?:\.|->)update\s*=\s*(false|0)\b', text):
            setters.append((n, m.group(0)))
    check(len(builds) == 1 and builds[0][0] == 'board.c' and builds[0][1] in re.sub(r'/\*.*?\*/', '', fill, flags=re.S),
          'board-emu-v2: the one build-mode cursor must be fill()\'s in board.c; found %s' % builds)
    check(not setters, 'board-emu-v2: a statement sets a cursor to build mode: %s' % setters)
    return files


def tag_pin_check():
    """R1 baseline pin: a local fw/tmg22 tag, when present, must resolve to TMG22_COMMIT."""
    r = subprocess.run(['git', '-C', FW, 'rev-parse', '--verify', '-q', TMG22_TAG + '^{commit}'], capture_output=True, text=True)
    if r.returncode == 0:
        check(r.stdout.strip() == TMG22_COMMIT, '%s resolves to %s, not the pinned %s' % (TMG22_TAG, r.stdout.strip(), TMG22_COMMIT))


def tmg22_check(text, tables):
    """R1: the default-chain tables equal fw/tmg22's. Returns {name: digest} for the report."""
    inside = subprocess.run(['git', '-C', FW, 'rev-parse', '--is-inside-work-tree'], capture_output=True, text=True)
    if inside.returncode != 0:   # a plain copy of the tree (the host runner's CLOCK_PLAIN_ZERO flip): skipped loudly, not failed
        # TMG24: said as a SKIP on stderr as well as stdout (as stock_base_test.py and board_record_data_test.py say theirs),
        # and the PASS line then names R1 as skipped instead of claiming it
        msg = ('SKIP R1 default-chain and boot-path checks: %s is not in a git checkout, so %s cannot be read'
               % (FW, TMG22_TAG))
        print(msg)
        print(msg, file=sys.stderr)
        return None
    tag_pin_check()
    git = subprocess.run(['git', '-C', FW, 'show', '%s:%s' % (TMG22_COMMIT, TMG22_INC)], capture_output=True, text=True)
    if not check(git.returncode == 0 and 'tft_lat24_font' in git.stdout,
                 'git show %s:%s failed (the tag is needed to check R1): %s' % (TMG22_TAG, TMG22_INC, git.stderr.strip())):
        return {}
    old = parse_inc(git.stdout)
    out = {}
    for name in CHAIN:
        a, b = c_block(text, name), c_block(git.stdout, name)
        check(a is not None and a == b, '%s: the C text differs from %s (board off must equal TMG22)' % (name, TMG22_TAG))
        if name in tables and name in old:
            d = full_digest(tables[name])
            check(d == full_digest(old[name]), '%s: digest %s differs from %s\'s' % (name, d, TMG22_TAG))
            out[name] = d
    for name, block in G.stored24().items():
        if name == 'ext24':
            continue   # no image stored it; tests/font_double_test.py pins its text
        check(name in STORED24 and block == c_block(git.stdout, name),
              '%s: the generator\'s stored table differs from %s (the 24 px reference)' % (name, TMG22_TAG))
    return out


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
    check(sorted(tables) == sorted({'cjk12', 'clk72', 'ext12', 'ico48', 'lat12', 'tbi24'} | set(PIXEL_CLOCKS) | set(DRAWN)),
          'tables: %s' % sorted(tables))
    check(hashlib.sha256(open(CLOCK_TXT, 'rb').read()).hexdigest() == G.CLOCK_DIGITS_SHA256, 'clock-digits.txt is not the pinned file')
    check(hashlib.sha256(open(CLOCK_TABLES_TXT, 'rb').read()).hexdigest() == G.CLOCK_TABLES_SHA256, 'clock-tables.txt is not the pinned file')
    check(sorted(G.PLAIN_ZERO_SCALES) == sorted(PIXEL_CLOCKS.values()) and G.CLOCK_SCALE == 6 and sorted(G.CLOCK_SCALES) == [2, 4, 8],
          'every pixel clock table (2x, 4x, 6x, 8x) must take the plain zero with CLOCK_PLAIN_ZERO: %s' % (G.PLAIN_ZERO_SCALES,))
    icons = read_icons()
    check(len(icons) == 46, '%d icons of 12x12 in pixel-icons.txt, 46 expected' % len(icons))
    check(hashlib.sha256(open(ICONS_TXT, 'rb').read()).hexdigest() == G.ICONS_SHA256, 'pixel-icons.txt is not the pinned file')
    icon_set = set(range(0xE000, 0xE000 + len(icons)))
    lat_icons = dict(lat)
    for i, (_, grid) in enumerate(icons):
        lat_icons[0xE000 + i] = (12, (12, 12, 0, -2), [int(r.replace('#', '1').replace('.', '0'), 2) for r in grid])
    lat_set = set(range(0x20, 0x7F)) | (set(range(0xA0, 0x100)) - {0xAD}) | set(G.LAT_PUNCT)
    row1 = {ord(bytes([0xA1, b]).decode('gb2312')) for b in range(0xA1, 0xFF)}
    target = set(hanzi) | set(range(0x20, 0x7F)) | row1 | set(range(0xFF01, 0xFF5F))
    target |= {c for c in range(0x21, 0x7F) if not chr(c).isalnum()}
    cjk_set = {c for c in target if c in zh}
    check(len(lat_set) == 198 and len(target) == 3781 and len(cjk_set) == 3750, 'set sizes %d %d %d' % (len(lat_set), len(target), len(cjk_set)))
    clk_set = set(range(0x30, 0x3B))
    # This test's own copy of ext12's rule: what the latin file draws of Latin Extended-A and -B, Greek and Cyrillic
    ext_set = {c for lo, hi in ((0x0100, 0x024F), (0x0370, 0x04FF)) for c in range(lo, hi + 1) if c in lat}
    check(len(ext_set) == 491, 'ext12 set: %d code points' % len(ext_set))
    # and of the single characters named for it: from the zh_hans file, the minus sign drawn as that file's en dash
    named = set(map(ord, '兹咚咻哦噢嘈匝挝聆虔陀〇' '呃呗呦咔咦哒唔啧啾喔喵喽嗒嗖嗨嗯嗷嘍嘞噗欸诶' '‐‑–—‚„•℉™⅓⅔↔↖↗↘↙⇒①②③④⑤⑥⑦⑧⑨⑩▪▫▶►▼◀◦♡♥♪♫ẞ￥'))
    # and the hanzi of GB2312 level 1 that neither the 3,500 list nor these names have: rows 16 to 55, of which row 55 ends five places early
    level1 = [ord(bytes([a, b]).decode('gb2312')) for a in range(0xB0, 0xD8) for b in range(0xA1, 0xFA if a == 0xD7 else 0xFF)]
    rest = set(level1) - cjk_set - named
    check(len(level1) == 3755 and len(rest) == 375 and set(map(ord, '哇俞娟倪娥嘻')) <= rest, 'GB2312 level 1 in ext12: %d hanzi' % len(rest))
    same = {'−': '–', '∆': 'Δ', '∑': 'Σ'}   # drawn as another character of that file
    drawn_signs = '‹›₩€₹℡√∞≈≠≤≥⚠✓✗'        # in neither file: pixel-signs.txt
    ext = {**lat, **{c: zh[c] for c in named | rest}, **{ord(c): zh[ord(o)] for c, o in same.items()}}
    check(hashlib.sha256(open(SIGNS_TXT, 'rb').read()).hexdigest() == G.PIXEL_SIGNS_SHA256, 'pixel-signs.txt is not the pinned file')
    signs = {}
    for c in drawn_signs:
        w, h, rows = read_grid(SIGNS_TXT, 'u%04x' % ord(c))
        check(w in (6, 12) and h == 12, 'pixel-signs.txt: U+%04X is not a cell of 6x12 or 12x12' % ord(c))
        ext[ord(c)] = signs[c] = (w, (w, h, 0, -2), [int(r.replace('#', '1').replace('.', '0'), 2) for r in rows])
    check(sum(l.startswith('icon ') for l in open(SIGNS_TXT, encoding='ascii')) == 15, 'pixel-signs.txt does not hold 15 signs')
    check(not [c for c in [*same, *drawn_signs] if ord(c) in lat or ord(c) in zh], 'a sign of ours stands for one that the font draws')
    # they stand like the font's own: money in the digits' box, the bars of the relation signs where =, + and +- have theirs
    check(all(G.tight(signs[c])[:5] == G.tight(lat[ord('8')])[:5] for c in '₩€₹'), 'a currency sign is not in the box of the digits')
    ink = lambda g: {(x, y) for x, y in bdf_pixels(g, 1)[1]}
    bar = lambda g, y: {x for x, v in ink(g) if v == y} >= set(range(5))
    check(all(bar(lat[ord('=')], y) and bar(signs['≠'], y) for y in (2, 4)), 'the bars of U+2260 are not those of =')
    check(all(bar(g, 0) for g in (lat[0xB1], signs['≤'], signs['≥'])), 'the bar of U+2264 or U+2265 is not that of U+00B1')
    # and they point the right way: the tip of an angle, its middle row (4 above the baseline for U+2264, U+2265; 3 for U+2039, U+203A), against its ends
    tip = {c: {x for x, v in ink(signs[c]) if v == y} for c, y in (('≤', 4), ('≥', 4), ('‹', 3), ('›', 3))}
    ends = {c: {x for x, v in ink(signs[c]) if v == y} for c, y in (('≤', 6), ('≥', 6), ('‹', 5), ('›', 5))}
    check(all(tip[c] and ends[c] and max(tip[c]) < min(ends[c]) for c in '≤‹') and all(tip[c] and ends[c] and min(tip[c]) > max(ends[c]) for c in '≥›'),
          'U+2264, U+2265, U+2039 or U+203A points the wrong way')
    ext_set |= named | rest | set(map(ord, same)) | set(map(ord, drawn_signs))
    check(len(named) == 74 and len(ext_set) == 958 and not ext_set & (lat_set | cjk_set), 'ext12 with its named characters: %d code points' % len(ext_set))
    check(G.tight(ext[0x2212])[1:5] == (5, 1, 0, 3) and G.tight(zh[0x2B])[1:5] == (5, 5, 0, 1), 'the minus sign is not the bar of the plus sign')
    mark_set = set(range(0xE000 + len(icons), 0xE000 + len(icons) + len(MARKS)))
    for i, name in enumerate(MARKS):
        w, h, rows = read_grid(ICONS_TXT, name)
        lat_icons[0xE000 + len(icons) + i] = (w, (w, h, 0, 10 - h), [int(r.replace('#', '1').replace('.', '0'), 2) for r in rows])
    clock = dict(lat)
    zw, zh_, zrows = read_grid(CLOCK_TXT, 'zero-plain')
    zadv, zbw, zbh, zox, zoy, _ = G.tight(lat[0x30])
    check((zw, zh_) == (zbw, zbh) == (5, 8), 'zero-plain is not 5x8, or the font zero is not')
    plain = G.CLOCK_PLAIN_ZERO   # the generator's switch: this test follows it
    if plain:
        clock[0x30] = (zadv, (zw, zh_, zox, zoy), [int(r.replace('#', '1').replace('.', '0'), 2) for r in zrows])
    stored = parse_inc('\n'.join(G.stored24().values()))   # the 24 px reference decodes to the font's pixels doubled
    check(sorted(stored) == sorted(STORED24), 'stored24(): %s' % sorted(stored))
    want = {'lat12': (lat, lat_set, 1), 'lat24': (lat, lat_set, 2), 'cjk12': (zh, cjk_set, 1), 'cjk24': (zh, cjk_set, 2),
            'ext12': (ext, ext_set, 1), 'ext24': (ext, ext_set, 2),
            'clk72': (clock, clk_set, 6), 'ico48': (lat_icons, icon_set, 4), 'tbi24': (lat_icons, icon_set | mark_set, 2)}
    glyphs = 0
    for name, (font, cps, scale) in want.items():
        t = stored.get(name) if name in STORED24 else tables.get(name)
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
    for name, (n, ncmaps, digest) in PRE_EXPAND.items():
        if name in tables or name in stored:
            check(font_digest(tables.get(name) or stored[name], n, ncmaps) == digest, '%s: the font records differ from the pre-expand tables' % name)
    chain = tmg22_check(text, tables)
    scanned = boot_path_check() if chain is not None else None
    for name, t in tables.items():   # private use only in the board's own tables
        pua = [cp for cp in range(0xE000, 0xF900) if glyph_id(t['cmaps'], cp)]
        check(not pua or name in ('tbi24', 'ico48'), '%s holds private-use code points (U+%04X..)' % (name, pua[0] if pua else 0))
    if 'tbi24' in tables:
        check([c[:3] for c in tables['tbi24']['cmaps']] == [(RUN, 0xE000, len(icons) + len(MARKS))], 'tbi24: the icon and mark cmap')
        for i, name in enumerate(MARKS):
            w, h, rows = read_grid(ICONS_TXT, name)
            gid = glyph_id(tables['tbi24']['cmaps'], 0xE000 + len(icons) + i)
            adv, pixels = decode(tables['tbi24'], gid) if gid else (0, set())
            want_px = {(2 * c + a, 2 * (9 - r) + b) for r in range(h) for c in range(w) if rows[r][c] == '#' for a in range(2) for b in range(2)}
            # the top row of a mark is the top row of the line (row 0 at 9 above the baseline at 1x, BBX w h 0 10-h)
            check(adv == 2 * w * 16 and pixels == want_px, 'tbi24: mark %s does not round-trip' % name)
        if 'ico48' in tables:
            for i, (iname, grid) in enumerate(icons):
                gid = glyph_id(tables['ico48']['cmaps'], 0xE000 + i)
                adv, pixels = decode(tables['ico48'], gid) if gid else (0, set())
                check(gid == 1 + i and adv == 48 * 16 and grid_of(pixels, 4) == grid, 'ico48: icon %s (U+%04X) does not round-trip' % (iname, 0xE000 + i))
        for scale, name in ((2, 'tbi24'),):
            for i, (iname, grid) in enumerate(icons):
                gid = glyph_id(tables[name]['cmaps'], 0xE000 + i)
                adv, pixels = decode(tables[name], gid) if gid else (0, set())
                check(gid == 1 + i and adv == 12 * scale * 16 and grid_of(pixels, scale) == grid,
                      '%s: icon %s (U+%04X) does not round-trip' % (name, iname, 0xE000 + i))
    if 'lat12' in tables and 'clk72' in tables:
        for cp in sorted(clk_set - ({0x30} if plain else set())):
            adv, pixels = decode(tables['clk72'], glyph_id(tables['clk72']['cmaps'], cp))
            adv12, pixels12 = decode(tables['lat12'], glyph_id(tables['lat12']['cmaps'], cp))
            check(adv == 6 * adv12 and pixels == {(6 * x + i, 6 * y + j) for x, y in pixels12 for i in range(6) for j in range(6)},
                  'clk72 U+%04X is not the lat12 glyph six times' % cp)
        # the plain zero: the grid placed in the font zero's box (its bottom row zoy above the baseline), six times
        adv, pixels = decode(tables['clk72'], glyph_id(tables['clk72']['cmaps'], 0x30))
        want0 = {(6 * (zox + c) + i, 6 * (zoy + 7 - r) + j) for r in range(8) for c in range(5) if zrows[r][c] == '#'
                 for i in range(6) for j in range(6)}
        adv12, pixels12 = decode(tables['lat12'], glyph_id(tables['lat12']['cmaps'], 0x30))
        if plain:
            check(adv == 6 * adv12 and pixels == want0, 'clk72: the zero is not clock-digits.txt zero-plain six times')
            check(pixels12 != {(x // 6, y // 6) for x, y in pixels}, 'lat12: the text zero must keep the font zero (its mark)')
        check(('with a redrawn plain zero' in text) == plain and ('(with a redrawn plain zero)' in text) == plain,
              'the notice and the .inc header must name the redrawn zero exactly when CLOCK_PLAIN_ZERO is on')
    # The pixel clock tables at 2x, 4x, 6x and 8x: digits 1..9 and the colon are the decoded lat12 glyphs
    # with every pixel n times; the zero is clock-digits.txt's zero-plain n times, in the font zero's box, with its
    # advance, while CLOCK_PLAIN_ZERO is on, and the font zero n times while it is off (clk72 is checked above as well).
    clock_glyphs = 0
    zero12 = decode(tables['lat12'], glyph_id(tables['lat12']['cmaps'], 0x30)) if 'lat12' in tables else (0, set())
    plain_px = read_plain_zero()
    check(min(x for x, _ in zero12[1]) == 0 and max(x for x, _ in zero12[1]) == 4 and min(y for _, y in zero12[1]) == 0 and
          max(y for _, y in zero12[1]) == 7 and plain_px != zero12[1], 'the plain zero is not in the font zero\'s 5x8 box')
    for name, n in PIXEL_CLOCKS.items():
        t = tables.get(name)
        if not check(t is not None and 'lat12' in tables, 'missing table ' + name):
            continue
        check(t['metrics'] == (12 * n, 2 * n, -2 * n, n), '%s metrics %s' % (name, t['metrics']))
        found = {cp for cp in range(0x10000) if glyph_id(t['cmaps'], cp)}
        check(found == clk_set, '%s: code points %s' % (name, sorted(found)[:12]))
        for cp in sorted(clk_set):
            adv, pixels = decode(t, glyph_id(t['cmaps'], cp))
            adv12, pixels12 = decode(tables['lat12'], glyph_id(tables['lat12']['cmaps'], cp))
            src = plain_px if (cp == 0x30 and plain) else pixels12
            check(adv == n * adv12 and pixels == {(n * x + i, n * y + j) for x, y in src for i in range(n) for j in range(n)},
                  '%s U+%04X is not %s %d times' % (name, cp, 'the plain zero' if src is plain_px else 'the lat12 glyph', n))
            clock_glyphs += 1
    # The segment and dot-matrix tables: glyph by glyph the drawings of clock-tables.txt, at their box on the baseline,
    # with their advances; line height = the box height, base line 0.
    drawn = read_drawn()
    for name, key in DRAWN.items():
        t = tables.get(name)
        if not check(t is not None and key in drawn, 'missing table ' + name):
            continue
        h = int(re.sub(r'\D', '', name))
        check(t['metrics'] == (h, 0, 0, 0), '%s metrics %s' % (name, t['metrics']))
        found = {cp for cp in range(0x10000) if glyph_id(t['cmaps'], cp)}
        check(found == clk_set == set(drawn[key]), '%s: code points %s' % (name, sorted(found)[:12]))
        for cp in sorted(clk_set):
            adv, pixels = decode(t, glyph_id(t['cmaps'], cp))
            want_adv, want_pixels = drawn[key][cp]
            check(adv == 16 * want_adv and pixels == want_pixels, '%s differs from clock-tables.txt at U+%04X' % (name, cp))
            clock_glyphs += 1
    head = open(ICONS_H, encoding='ascii').read() if os.path.exists(ICONS_H) else ''
    defs = re.findall(r'#define (TB_ICON_\w+?) +0x([0-9A-F]{4})\n#define (TB_ICON_\w+)_U8 +"((?:\\x[0-9a-f]{2})+)"', head)
    check(len(defs) == len(icons) and '#define TB_ICON_COUNT %d\n' % len(icons) in head, 'tb_icons.h: %d icon defines' % len(defs))
    mdefs = re.findall(r'#define (TB_MARK_\w+?) +0x([0-9A-F]{4})\n', head)
    check([(m, int(c, 16)) for m, c in mdefs] == [('TB_MARK_' + re.sub(r'[^A-Z0-9]', '_', n.upper()), 0xE000 + len(icons) + i)
                                                 for i, n in enumerate(MARKS)] and '#define TB_MARK_COUNT 6\n' in head,
          'tb_icons.h: mark defines %s' % mdefs)
    for i, ((iname, _), (macro, cp, macro_u8, u8)) in enumerate(zip(icons, defs)):
        check(macro == macro_u8 == 'TB_ICON_' + re.sub(r'[^A-Z0-9]', '_', iname.upper()) and int(cp, 16) == 0xE000 + i
              and bytes.fromhex(u8.replace('\\x', '')) == chr(0xE000 + i).encode('utf-8'), 'tb_icons.h: %s' % iname)
    check('TFT_NOTICE("Fusion Pixel Font 12px Mono 2026.11.10, Copyright (c) 2022, TakWolf' in text, 'in-image notice missing')
    check('SIL Open Font License, Version 1.1' in text, 'licence name missing')
    lic = os.path.join(FW, 'src', 'font-v1', 'LICENSES')
    # the four Fusion texts, and TMG23's Unifont text (tools/font16_tables.py; tests/font16_tables_test.py checks it)
    check(sorted(os.listdir(lic)) == sorted([c for c, _ in G.LICENSES.values()] + ['unifont-OFL.txt']),
          'LICENSES/ is not exactly the four licence texts and unifont-OFL.txt')
    if failures:
        print('FAIL font tables:\n  ' + '\n  '.join(failures[:40]) + ('\n  ...' if len(failures) > 40 else ''))
        return 1
    if chain is not None:
        print('R1 default-chain tables equal %s (C text and full digest): %s' % (
            TMG22_TAG, ', '.join('%s %s' % (n, chain[n]) for n in CHAIN if n in chain)))
        print('R1 boot path: font_test.c %s equal %s\'s text; %d source files scanned: board fonts named only in font-v1 and '
              'the board tree; tft_icon24_font_new only in tb_icon_label, after its update-mode return; the one build-mode '
              'cursor is fill()\'s; %s have the text pinned here' % (', '.join(BOOT_PATH), TMG22_TAG, scanned, ', '.join(BOOT_PATH_TEXT24)))
    print('PASS font tables: font_tables.inc and tb_icons.h equal the regeneration; %d glyphs in 6 tables and the three '
          '24 px reference tables decode by fmt_txt rules to the font file pixels (24 px doubled, clock x6) or the icon grids, with their advances; every '
          'code point 0..0xFFFF finds a glyph exactly when its table should hold it; %s and no table but tbi24 and ico48 '
          'holds a private-use code point; %d icons '
          'round-trip at 2x (tbi24) and 4x (ico48); the %d marks round-trip in tbi24; the clock digits are the 12 px glyphs x6%s; the font records of lat12, lat24, cjk12 and cjk24 equal the '
          'pre-expand digests; notice and 4 licence texts present; stage 3b: %d clock glyphs in 10 tables equal the 12 px '
          'glyphs x2, x4, x6, x8%s, and the segment and dot-matrix drawings of clock-tables.txt, with their advances' % (
              glyphs, 'lat12 and cjk12, and the 24 px reference, are byte for byte fw/tmg22\'s' if chain is not None else
              'R1 SKIPPED (not a git checkout: lat12, cjk12 and the 24 px reference NOT compared with fw/tmg22, boot path NOT '
              'checked)', len(icons), len(MARKS), ' with the plain zero' if plain else ' (CLOCK_PLAIN_ZERO off: the font zero)', clock_glyphs,
              ' with the plain zero of clock-digits.txt' if plain else ' with the font zero (CLOCK_PLAIN_ZERO off)'))
    return 0


if __name__ == '__main__':
    sys.exit(main())
