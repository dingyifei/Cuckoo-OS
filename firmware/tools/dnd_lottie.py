#!/usr/bin/env python3
"""Generate the Do Not Disturb overlay's lottie (TMG25) from its SVG sources. Never connects to a device.

  python3 -I firmware/tools/dnd_lottie.py            # write the outputs
  python3 -I firmware/tools/dnd_lottie.py --check    # exit 1 unless every output is byte-identical to the regeneration

Inputs (read only):
  assets/dnd/svg/dnd-moon.svg   the moon on the 60 px canvas: the path of assets/menu-icons/svg/07-do-not-disturb.svg
                                (refused when it differs) in a translate, its stroke width and caps; lens-full
  assets/dnd/svg/dnd-off.svg    the same path and translate at lens-mid (the off form)
  assets/dnd/svg/dnd-ring.svg   the progress ring: the track circle (centre, radius, stroke width) at lens-track and
                                an example fill arc at lens-full
  src/common-v1/tio_ui.h        the lens ramp (TIO_LENS_FULL, TIO_LENS_MID, TIO_LENS_TRACK); every SVG colour must be
                                the token it stands for
Outputs:
  assets/dnd/dnd-overlay.json   the lottie (no trailing newline, so it equals the include's string byte for byte): 60x60, 30 fps, frames 0..89, shape layers of gr/sh/el/st/tr only, no
                                animated property (each layer is shown from its ip to its op)
  src/dnd-v1/dnd_lottie.inc     the same JSON as a C string for the module (dnd_lottie_json, DND_LOTTIE_BYTES)
  assets/dnd/preview/frame-NN.svg  frames 0, 40 and 89 drawn from the JSON's own beziers (for the design board)

Timeline (stock's overlay shows frame 0 on its on, wake-hint and phone pages, plays frames 0..89 while the knob is
held (3 s at 30 fps; a release plays it back), and shows frame 89 on its off page):
  moon       lens-full, frames 0..83
  moon-off   lens-mid, frames 84..89
  track      lens-track ring, frames 1..83
  fill-KK    lens-full 12-degree arc KK (0..29) clockwise from 12 o'clock, frames ceil(2.7 (KK + 1))..83, so the ring
             is full at frame 81
Standard library only; the output depends on nothing but the inputs.
"""
import argparse
import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FW = os.path.normpath(os.path.join(HERE, '..'))
SRC_SVG = os.path.join(FW, 'assets', 'dnd', 'svg')
ICON07 = os.path.join(FW, 'assets', 'menu-icons', 'svg', '07-do-not-disturb.svg')
TIO_UI = os.path.join(FW, 'src', 'common-v1', 'tio_ui.h')
OUT_JSON = os.path.join(FW, 'assets', 'dnd', 'dnd-overlay.json')
OUT_INC = os.path.join(FW, 'src', 'dnd-v1', 'dnd_lottie.inc')
PREVIEW_FRAMES = (0, 40, 89)
PREVIEW = os.path.join(FW, 'assets', 'dnd', 'preview')

CANVAS = 60
FPS = 30
FRAMES = 90           # op: frames 0..89; at 30 fps the hold takes 3 s, as stock's
FILL_ARCS = 30        # 12 degrees each
FILL_STEP = 2.7       # arc k is shown from frame ceil(FILL_STEP * (k + 1)): the ring is full at frame 81
RING_END = 84         # the track and fill end, and the moon swaps to lens-mid, at this frame
DIGITS = 3            # coordinates are rounded to this many decimals
LC_BUTT, LC_ROUND, LJ_ROUND = 1, 2, 2


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


def ramp(text=None):
    """The lens ramp from tio_ui.h: {name: 0xRRGGBB}."""
    text = read(TIO_UI) if text is None else text
    out = {}
    for name in ('FULL', 'HIGH', 'MID', 'TRACK'):
        m = re.search(r'#define TIO_LENS_%s\s+0x([0-9a-fA-F]{6})u' % name, text)
        if not m:
            raise SystemExit('tio_ui.h: TIO_LENS_%s not found' % name)
        out[name.lower()] = int(m.group(1), 16)
    return out


def lottie_colour(rgb):
    """[r, g, b, 1] with each channel /255 rounded to 6 decimals (0 and 1 written as integers)."""
    out = []
    for s in (16, 8, 0):
        v = round(((rgb >> s) & 255) / 255, 6)
        out.append(int(v) if v == int(v) else v)
    return out + [1]


def svg_hex(rgb):
    return '#%06x' % rgb


def one(pattern, text, what):
    found = re.findall(pattern, text)
    if len(found) != 1:
        raise SystemExit('%s: expected one match of %s, found %d' % (what, pattern, len(found)))
    return found[0]


def moon_source(name, token, colours):
    """(path d, (tx, ty), stroke width) of a moon SVG, checked against icon 07 and its colour token."""
    text = read(os.path.join(SRC_SVG, name))
    icon = read(ICON07)
    d = one(r'<path d="([^"]+)"', text, name)
    if d != one(r'<path d="([^"]+)"', icon, 'icon 07'):
        raise SystemExit('%s: the moon path is not icon 07\'s (assets/menu-icons/svg/07-do-not-disturb.svg)' % name)
    tx, ty = one(r'transform="translate\(([-0-9.]+) ([-0-9.]+)\)"', text, name)
    width = float(one(r'stroke-width="([0-9.]+)"', text, name))
    if width != float(one(r'stroke-width="([0-9.]+)"', icon, 'icon 07')):
        raise SystemExit('%s: stroke width differs from icon 07' % name)
    if one(r'stroke="(#[0-9a-f]{6})"', text, name) != svg_hex(colours[token]):
        raise SystemExit('%s: stroke colour is not TIO_LENS_%s' % (name, token.upper()))
    if one(r'stroke-linecap="(\w+)"', text, name) != 'round' or one(r'stroke-linejoin="(\w+)"', text, name) != 'round':
        raise SystemExit('%s: the moon has round caps and joins' % name)
    return d, (float(tx), float(ty)), width


def ring_source(colours):
    text = read(os.path.join(SRC_SVG, 'dnd-ring.svg'))
    circle = one(r'(<circle id="track"[^>]*>)', text, 'dnd-ring.svg track')
    num = lambda k: float(one(r'\b%s="([0-9.]+)"' % k, circle, 'dnd-ring.svg track ' + k))
    cx, cy, r, w = num('cx'), num('cy'), num('r'), num('stroke-width')
    if one(r'stroke="(#[0-9a-f]{6})"', circle, 'track') != svg_hex(colours['track']):
        raise SystemExit('dnd-ring.svg: the track is not TIO_LENS_TRACK')
    arc = one(r'(<path id="fill"[^>]*>)', text, 'dnd-ring.svg fill')
    if one(r'stroke="(#[0-9a-f]{6})"', arc, 'fill') != svg_hex(colours['full']):
        raise SystemExit('dnd-ring.svg: the fill is not TIO_LENS_FULL')
    if float(one(r'stroke-width="([0-9.]+)"', arc, 'fill')) != w:
        raise SystemExit('dnd-ring.svg: the fill and the track differ in width')
    return (cx, cy), r, w


def tokens(d):
    return re.findall(r'[MmAaZz]|-?[0-9]*\.?[0-9]+', d)


def parse_path(d):
    """The icon's path: M x y, then arcs (relative a) and z. Returns (start, [(rx, large, sweep, end), ...])."""
    t = tokens(d)
    i = 0
    if t[i] != 'M':
        raise SystemExit('path must start with M')
    x, y = float(t[1]), float(t[2])
    start = (x, y)
    i = 3
    arcs, cmd = [], None
    while i < len(t):
        if t[i] in 'Aa':
            cmd = t[i]
            i += 1
            continue
        if t[i] in 'Zz':
            i += 1
            continue
        if cmd is None:
            raise SystemExit('only arcs after the move')
        rx, ry, rot, large, sweep, ex, ey = (float(v) for v in t[i:i + 7])
        i += 7
        if rx != ry or rot != 0:
            raise SystemExit('only circular arcs')
        if cmd == 'a':
            ex, ey = x + ex, y + ey
        arcs.append((rx, int(large), int(sweep), (ex, ey)))
        x, y = ex, ey
    if (x, y) != start:
        raise SystemExit('the path does not close on its start')
    return start, arcs


def arc_centre(p0, p1, r, large, sweep):
    """SVG arc endpoint to centre form (SVG 1.1 F.6.5, no rotation): (centre, radius, start angle, sweep angle). A
    radius too small for the chord is scaled up as SVG does (F.6.6): icon 07's inner arc (13.5 on a 27.31 chord) is
    drawn as the half circle of radius 13.66 on that chord."""
    x1p, y1p = (p0[0] - p1[0]) / 2, (p0[1] - p1[1]) / 2
    lam = (x1p * x1p + y1p * y1p) / (r * r)
    if lam > 1:
        r *= math.sqrt(lam)
    num = r * r * r * r - r * r * y1p * y1p - r * r * x1p * x1p
    den = r * r * y1p * y1p + r * r * x1p * x1p
    sq = math.sqrt(max(0.0, num / den))
    sign = -1 if large == sweep else 1
    cxp, cyp = sign * sq * y1p, -sign * sq * x1p
    cx, cy = cxp + (p0[0] + p1[0]) / 2, cyp + (p0[1] + p1[1]) / 2
    a0 = math.atan2((y1p - cyp) / r, (x1p - cxp) / r)
    a1 = math.atan2((-y1p - cyp) / r, (-x1p - cxp) / r)
    delta = a1 - a0
    if sweep and delta < 0:
        delta += 2 * math.pi
    if not sweep and delta > 0:
        delta -= 2 * math.pi
    return (cx, cy), r, a0, delta


def arc_cubics(c, r, a0, delta):
    """The arc as cubics of at most 90 degrees: [(p0, c1, c2, p3)]."""
    n = max(1, math.ceil(abs(delta) / (math.pi / 2) - 1e-9))
    step = delta / n
    k = 4 / 3 * math.tan(step / 4)
    out = []
    for j in range(n):
        u, v = a0 + j * step, a0 + (j + 1) * step
        p0 = (c[0] + r * math.cos(u), c[1] + r * math.sin(u))
        p3 = (c[0] + r * math.cos(v), c[1] + r * math.sin(v))
        c1 = (p0[0] - k * r * math.sin(u), p0[1] + k * r * math.cos(u))
        c2 = (p3[0] + k * r * math.sin(v), p3[1] - k * r * math.cos(v))
        out.append((p0, c1, c2, p3))
    return out


def rnd(v):
    v = round(v, DIGITS)
    return 0 if v == 0 else (int(v) if v == int(v) else v)


def pt(p):
    return [rnd(p[0]), rnd(p[1])]


def closed_shape(cubics):
    """A closed lottie path from consecutive cubics (the last one ends at the first one's start)."""
    v, i, o = [], [], []
    n = len(cubics)
    for j, (p0, c1, _, _) in enumerate(cubics):
        prev = cubics[j - 1]
        v.append(pt(p0))
        o.append(pt((c1[0] - p0[0], c1[1] - p0[1])))
        i.append(pt((prev[2][0] - p0[0], prev[2][1] - p0[1])))
    assert n >= 2
    return {'i': i, 'o': o, 'v': v, 'c': True}


def open_shape(cubic):
    p0, c1, c2, p3 = cubic
    return {'i': [[0, 0], pt((c2[0] - p3[0], c2[1] - p3[1]))], 'o': [pt((c1[0] - p0[0], c1[1] - p0[1])), [0, 0]],
            'v': [pt(p0), pt(p3)], 'c': False}


def static(k):
    return {'a': 0, 'k': k}


def stroke(rgb, width, cap):
    return {'ty': 'st', 'c': static(lottie_colour(rgb)), 'o': static(100), 'w': static(rnd(width)), 'lc': cap, 'lj': LJ_ROUND}


def transform():
    return {'ty': 'tr', 'p': static([0, 0]), 'a': static([0, 0]), 's': static([100, 100]), 'r': static(0), 'o': static(100)}


def layer(ind, name, item, st, ip, op):
    return {'ddd': 0, 'ind': ind, 'ty': 4, 'nm': name, 'sr': 1,
            'ks': {'o': static(100), 'r': static(0), 'p': static([0, 0, 0]), 'a': static([0, 0, 0]), 's': static([100, 100, 100])},
            'ao': 0, 'shapes': [{'ty': 'gr', 'nm': name, 'it': [item, st, transform()]}], 'ip': ip, 'op': op, 'st': 0, 'bm': 0}


def moon_cubics(d, shift):
    start, arcs = parse_path(d)
    cubics, p = [], start
    for r, large, sweep, end in arcs:
        c, r, a0, delta = arc_centre(p, end, r, large, sweep)
        cubics += arc_cubics(c, r, a0, delta)
        p = end
    return [tuple((q[0] + shift[0], q[1] + shift[1]) for q in cub) for cub in cubics]


def fill_ip(k):
    return math.ceil(round(FILL_STEP * (k + 1), 6))


def lottie():
    colours = ramp()
    d, shift, mw = moon_source('dnd-moon.svg', 'full', colours)
    d_off, shift_off, mw_off = moon_source('dnd-off.svg', 'mid', colours)
    if (d_off, shift_off, mw_off) != (d, shift, mw):
        raise SystemExit('dnd-off.svg: the off form must be the moon itself (path, translate and width)')
    centre, radius, rw = ring_source(colours)
    moon = {'ty': 'sh', 'ks': static(closed_shape(moon_cubics(d, shift)))}
    layers = [('moon', moon, stroke(colours['full'], mw, LC_ROUND), 0, RING_END),
              ('moon-off', moon, stroke(colours['mid'], mw, LC_ROUND), RING_END, FRAMES)]
    step = 2 * math.pi / FILL_ARCS
    for k in reversed(range(FILL_ARCS)):
        a0 = -math.pi / 2 + k * step
        cub = arc_cubics(centre, radius, a0, step)
        assert len(cub) == 1
        layers.append(('fill-%02d' % k, {'ty': 'sh', 'ks': static(open_shape(cub[0]))}, stroke(colours['full'], rw, LC_BUTT),
                       fill_ip(k), RING_END))
    layers.append(('track', {'ty': 'el', 'd': 1, 'p': static(pt(centre)), 's': static([rnd(2 * radius), rnd(2 * radius)])},
                   stroke(colours['track'], rw, LC_BUTT), 1, RING_END))
    doc = {'v': '5.8.1', 'fr': FPS, 'ip': 0, 'op': FRAMES, 'w': CANVAS, 'h': CANVAS, 'nm': 'dnd-overlay', 'ddd': 0,
           'assets': [],
           'layers': [layer(n + 1, name, item, st, ip, op) for n, (name, item, st, ip, op) in enumerate(layers)],
           'markers': []}
    return json.dumps(doc, separators=(',', ':'), ensure_ascii=True)


def c_include(text):
    assert text.isascii() and '\n' not in text
    esc = text.replace('\\', '\\\\').replace('"', '\\"')
    lines, i, width = [], 0, 116
    while i < len(esc):
        j = min(len(esc), i + width)
        while esc[i:j].endswith('\\') and not esc[i:j].endswith('\\\\'):
            j -= 1   # never split an escape
        lines.append('"%s"' % esc[i:j])
        i = j
    head = ('/* Generated by tools/dnd_lottie.py from assets/dnd/svg and assets/menu-icons/svg/07-do-not-disturb.svg; do not edit.\n'
            ' * The Do Not Disturb overlay\'s lottie (TMG25): the same bytes as assets/dnd/dnd-overlay.json. Stock\'s overlay\n'
            ' * gets it from dnd_lottie_load (dnd_overlay.c) in place of its own pack entry; nothing here is vendor art. */\n')
    out = head + '#define DND_LOTTIE_BYTES %du\n' % len(text)
    out += 'static const char dnd_lottie_json[DND_LOTTIE_BYTES + 1u] =\n' + '\n'.join(lines) + ';\n'
    assert all(len(l) <= 120 for l in out.split('\n')), 'a line over 120 columns'
    assert not re.search(r'(?<![0-9A-Za-z_])0x', out), 'a hex token in the include'
    return out


def bezier_d(k):
    v, i, o, closed = k['v'], k['i'], k['o'], k['c']
    f = lambda x: ('%.3f' % x).rstrip('0').rstrip('.')
    parts = ['M%s %s' % (f(v[0][0]), f(v[0][1]))]
    n = len(v)
    for j in range(n if closed else n - 1):
        a, b = v[j], v[(j + 1) % n]
        c1 = (a[0] + o[j][0], a[1] + o[j][1])
        c2 = (b[0] + i[(j + 1) % n][0], b[1] + i[(j + 1) % n][1])
        parts.append('C%s %s %s %s %s %s' % (f(c1[0]), f(c1[1]), f(c2[0]), f(c2[1]), f(b[0]), f(b[1])))
    return ' '.join(parts) + (' Z' if closed else '')


def preview(text, frame):
    """Frame `frame` of the JSON as an SVG: the layers whose ip <= frame < op, bottom first."""
    doc = json.loads(text)
    caps = {LC_BUTT: 'butt', LC_ROUND: 'round'}
    body = []
    for L in reversed(doc['layers']):
        if not L['ip'] <= frame < L['op']:
            continue
        item, st, _ = L['shapes'][0]['it']
        rgb = '#%02x%02x%02x' % tuple(round(x * 255) for x in st['c']['k'][:3])
        style = 'fill="none" stroke="%s" stroke-width="%s" stroke-linecap="%s" stroke-linejoin="round"' % (
            rgb, st['w']['k'], caps[st['lc']])
        if item['ty'] == 'el':
            (cx, cy), (w, _) = item['p']['k'], item['s']['k']
            body.append('<circle cx="%s" cy="%s" r="%s" %s/>' % (cx, cy, w / 2, style))
        else:
            body.append('<path d="%s" %s/>' % (bezier_d(item['ks']['k']), style))
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 60 60" width="60" height="60"><!-- Frame %d of '
            'assets/dnd/dnd-overlay.json, drawn by tools/dnd_lottie.py; do not edit. --><rect width="60" height="60" '
            'fill="#000000"/>%s</svg>\n') % (frame, ''.join(body))


def outputs():
    text = lottie()
    out = {OUT_JSON: text, OUT_INC: c_include(text)}
    for f in PREVIEW_FRAMES:
        out[os.path.join(PREVIEW, 'frame-%02d.svg' % f)] = preview(text, f)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--check', action='store_true', help='exit 1 unless every output equals the regeneration')
    args = ap.parse_args()
    out = outputs()
    if args.check:
        bad = []
        for path, data in out.items():
            try:
                same = read(path) == data
            except FileNotFoundError:
                same = False
            if not same:
                bad.append(os.path.relpath(path, FW))
        if bad:
            print('DND_LOTTIE_STALE: ' + ', '.join(bad))
            return 1
        print('DND_LOTTIE_OK: %d outputs equal the regeneration (JSON %d bytes)' % (len(out), len(out[OUT_JSON])))
        return 0
    for path, data in out.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(data)
    print('wrote %d outputs (JSON %d bytes)' % (len(out), len(out[OUT_JSON])))
    return 0


if __name__ == '__main__':
    sys.exit(main())
