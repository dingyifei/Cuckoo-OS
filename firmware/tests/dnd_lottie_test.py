#!/usr/bin/env python3
"""TMG25: the Do Not Disturb overlay's lottie (assets/dnd/dnd-overlay.json and src/dnd-v1/dnd_lottie.inc).

Host only, standard library only, no device I/O.
  python3 -I firmware/tests/dnd_lottie_test.py [--stock ZIP]

What it holds, each derived here from its own source rather than copied from tools/dnd_lottie.py:
  - the format stock's overlay plays: version 5.8.1, 30 fps, frames 0..89 (ip 0, op 90: the 3 s hold), 60 x 60;
    33 shape layers; shape items only gr/sh/el/st/tr; no animated property anywhere (a layer shows from its ip to
    its op); every group ends with its transform;
  - colours only from the lens ramp in src/common-v1/tio_ui.h: the moon lens-full, the off form lens-mid, the track
    lens-track and the fill lens-full (never swapped);
  - the timeline: frame 0 is the moon alone (stock shows it on its on, wake-hint and phone pages), the fill arcs come
    in one by one in clockwise order and the ring is full at frame 81, the ring is gone and the moon is lens-mid from
    frame 84, and frame 89 (stock's off page) is the off form alone;
  - the moon is icon 07 (assets/menu-icons/svg/07-do-not-disturb.svg) translated by (6, 6): each vertex on one of
    the icon's two circles within 0.01 px and the bezier at t = 0.25, 0.5 and 0.75 of each segment within 0.05 px
    (the circles' centres come from this test's own arc maths), and the vertices include both arc ends; the ring
    arcs lie on radius 25 within 0.05 px and each spans 12 degrees from 12 o'clock clockwise;
  - all ink (half the stroke width included) inside the 60 px canvas, and inside band M (tio_ui.h) with the lottie
    object at y 54 on the page, as dnd_overlay.c places it;
  - the include is the JSON byte for byte, with DND_LOTTIE_BYTES its length, ASCII only and no hex token;
  - tools/dnd_lottie.py --check: every output equals its regeneration;
  - --stock ZIP: our shape item types are a subset of stock's focus-mode entry in the ZIP's lotties.bin (found by
    the SHA-256 of its name);
  - self-check: planted faults (an animated property, a colour off the ramp, a moved moon vertex, a wrong ip, a
    swapped track colour, an extra shape type) are each refused.
"""
import argparse
import copy
import hashlib
import json
import math
import os
import re
import struct
import subprocess
import sys
import zipfile

FW = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
JSON_PATH = os.path.join(FW, 'assets', 'dnd', 'dnd-overlay.json')
INC_PATH = os.path.join(FW, 'src', 'dnd-v1', 'dnd_lottie.inc')
ICON07 = os.path.join(FW, 'assets', 'menu-icons', 'svg', '07-do-not-disturb.svg')
TIO_UI = os.path.join(FW, 'src', 'common-v1', 'tio_ui.h')
TOOL = os.path.join(FW, 'tools', 'dnd_lottie.py')
ALLOWED = {'gr', 'sh', 'el', 'st', 'tr'}
LAYERS = 33
SHIFT = (6.0, 6.0)        # icon 07's 48 grid into the 60 px canvas
RING_C, RING_R, ARCS = (30.0, 30.0), 25.0, 30
LOTTIE_Y = 54             # the lottie object's top on the page (dnd_overlay.c, TOP_MID)
STOCK_ENTRY = ('cadf6a6875649ecbc10fc90bc3c0ed1111bc4a3865be01d2206f30519eb9f569', 27)   # SHA-256 and length of its name


def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()


class Fail(Exception):
    pass


def need(cond, msg):
    if not cond:
        raise Fail(msg)


def tio_ui():
    """The lens ramp and the page bands from tio_ui.h (TIO_PX evaluated as the header defines it)."""
    t = read(TIO_UI)
    ppd = int(re.search(r'#define TIO_PPD_X10 (\d+)', t).group(1))
    px = lambda mdeg: (mdeg * ppd + 5000) // 10000
    page_h = int(re.search(r'#define TIO_PAGE_H (\d+)', t).group(1))
    bottom = px(int(re.search(r'#define TIO_RESERVE_BOTTOM TIO_PX\((\d+)\)', t).group(1)))
    edge = lambda name: min(px(int(re.search(r'#define %s TIO_EDGE\((\d+),TIO_PAGE_H-TIO_RESERVE_BOTTOM\)' % name, t).group(1))),
                            page_h - bottom)
    ramp = {n.lower(): int(re.search(r'#define TIO_LENS_%s\s+0x([0-9a-fA-F]{6})u' % n, t).group(1), 16)
            for n in ('FULL', 'HIGH', 'MID', 'TRACK')}
    return ramp, (edge('TIO_PAGE_T1'), edge('TIO_PAGE_M1'))


def rgb(colour):
    need(len(colour) == 4 and colour[3] == 1, 'colour %r is not [r, g, b, 1]' % (colour,))
    return sum(int(round(c * 255)) << s for c, s in zip(colour[:3], (16, 8, 0)))


def icon_circles():
    """Centres and radii of icon 07's two arcs, from the SVG's arc parameters, and the arc end points (48 grid).
    Own maths: the centre is on the chord's perpendicular bisector; of the two candidates, the one whose travel
    from the start in the sweep direction is more than half a turn exactly when the large-arc flag is set. A radius
    shorter than half the chord is the half circle on the chord (both candidates coincide), as SVG renders it."""
    d = re.search(r'<path d="([^"]+)"', read(ICON07)).group(1)
    nums = [float(x) for x in re.findall(r'-?[0-9]*\.?[0-9]+', d)]
    x, y = nums[0], nums[1]
    rest, out = nums[2:], []
    while rest:
        r, _, _, large, sweep, dx, dy = rest[:7]
        rest = rest[7:]
        p0, p1 = (x, y), (x + dx, y + dy)
        mx, my = (p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2
        half = math.hypot(dx, dy) / 2
        r = max(r, half)   # SVG draws a radius too small for its chord as the half circle on it
        h = math.sqrt(max(0.0, r * r - half * half))
        ux, uy = -dy / (2 * half), dx / (2 * half)
        chosen = None
        for s in (1, -1):
            c = (mx + s * h * ux, my + s * h * uy)
            a0 = math.atan2(p0[1] - c[1], p0[0] - c[0])
            a1 = math.atan2(p1[1] - c[1], p1[0] - c[0])
            travel = (a1 - a0) % (2 * math.pi) if sweep else (a0 - a1) % (2 * math.pi)
            if h < 1e-9 or (travel > math.pi) == bool(large):
                chosen = c
        out.append((chosen, r, p0, p1))
        x, y = p1
    return out


def cubic(p0, c1, c2, p3, t):
    u = 1 - t
    return tuple(u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d for a, b, c, d in zip(p0, c1, c2, p3))


def segments(k):
    v, i, o, closed = k['v'], k['i'], k['o'], k['c']
    n = len(v)
    out = []
    for j in range(n if closed else n - 1):
        a, b = v[j], v[(j + 1) % n]
        out.append((tuple(a), (a[0] + o[j][0], a[1] + o[j][1]), (b[0] + i[(j + 1) % n][0], b[1] + i[(j + 1) % n][1]), tuple(b)))
    return out


def walk(x, visit):
    if isinstance(x, dict):
        visit(x)
        for v in x.values():
            walk(v, visit)
    elif isinstance(x, list):
        for v in x:
            walk(v, visit)


def visible(doc, frame):
    return [L['nm'] for L in doc['layers'] if L['ip'] <= frame < L['op']]


def check(doc, ramp, bands):
    """Every rule on a parsed document; returns a summary dict or raises Fail."""
    need(doc.get('v') == '5.8.1' and doc.get('fr') == 30 and doc.get('ip') == 0 and doc.get('op') == 90, 'format v/fr/ip/op')
    need(doc.get('w') == 60 and doc.get('h') == 60, 'canvas is not 60 x 60')
    layers = doc['layers']
    need(len(layers) == LAYERS, '%d layers, not %d' % (len(layers), LAYERS))
    types, animated = set(), []

    def visit(x):
        if isinstance(x.get('ty'), str):
            types.add(x['ty'])
        if x.get('a') == 1:
            animated.append(x)
    walk(doc, visit)
    need(not animated, 'an animated property ("a": 1)')
    need(types <= ALLOWED, 'shape types outside %s: %s' % (sorted(ALLOWED), sorted(types - ALLOWED)))
    for n, L in enumerate(layers):
        need(L.get('ty') == 4 and L.get('ind') == n + 1, 'layer %d is not shape layer ind %d' % (n, n + 1))
        ks = L['ks']
        need(ks['o']['k'] == 100 and ks['r']['k'] == 0 and ks['p']['k'] == [0, 0, 0] and ks['a']['k'] == [0, 0, 0]
             and ks['s']['k'] == [100, 100, 100], 'layer %s transform is not the identity' % L['nm'])
        need(len(L['shapes']) == 1 and L['shapes'][0]['ty'] == 'gr', 'layer %s is not one group' % L['nm'])
        it = L['shapes'][0]['it']
        need(len(it) == 3 and it[1]['ty'] == 'st' and it[2]['ty'] == 'tr', 'layer %s group is not shape, stroke, transform' % L['nm'])
        tr = it[2]
        need(tr['p']['k'] == [0, 0] and tr['s']['k'] == [100, 100] and tr['r']['k'] == 0 and tr['o']['k'] == 100,
             'layer %s group transform is not the identity' % L['nm'])
    by = {L['nm']: L for L in layers}
    names = ['moon', 'moon-off'] + ['fill-%02d' % k for k in reversed(range(ARCS))] + ['track']
    need([L['nm'] for L in layers] == names, 'layer order is not moon, moon-off, fill-29..fill-00, track')
    colour = lambda nm: rgb(by[nm]['shapes'][0]['it'][1]['c']['k'])
    width = lambda nm: by[nm]['shapes'][0]['it'][1]['w']['k']
    ramp_values = set(ramp.values())
    for L in layers:
        need(colour(L['nm']) in ramp_values, 'layer %s colour %06x is not on the lens ramp' % (L['nm'], colour(L['nm'])))
    need(colour('moon') == ramp['full'] and colour('moon-off') == ramp['mid'], 'moon colours')
    need(colour('track') == ramp['track'], 'the track is not lens-track')
    need(all(colour('fill-%02d' % k) == ramp['full'] for k in range(ARCS)), 'a fill arc is not lens-full')
    # timeline
    need((by['moon']['ip'], by['moon']['op'], by['moon-off']['ip'], by['moon-off']['op']) == (0, 84, 84, 90), 'moon frames')
    need((by['track']['ip'], by['track']['op']) == (1, 84), 'track frames')
    ips = [by['fill-%02d' % k]['ip'] for k in range(ARCS)]
    need(all(by['fill-%02d' % k]['op'] == 84 for k in range(ARCS)), 'a fill arc does not end at 84')
    need(all(a < b for a, b in zip(ips, ips[1:])) and ips[0] >= 1 and ips[-1] == 81, 'fill ip not rising to 81: %s' % ips)
    need(ips == [math.ceil(round(2.7 * (k + 1), 6)) for k in range(ARCS)], 'fill ip is not ceil(2.7 (k + 1))')
    need(visible(doc, 0) == ['moon'], 'frame 0 is not the moon alone: %s' % visible(doc, 0))
    need(visible(doc, 89) == ['moon-off'] and visible(doc, 84) == ['moon-off'], 'frames 84..89 are not the off form alone')
    need(len([n for n in visible(doc, 81) if n.startswith('fill')]) == ARCS and len([n for n in visible(doc, 80) if n.startswith('fill')]) == ARCS - 1,
         'the ring is not full exactly at 81')
    # geometry: the moon
    moon_k = by['moon']['shapes'][0]['it'][0]['ks']['k']
    need(by['moon-off']['shapes'][0]['it'][0]['ks']['k'] == moon_k, 'the off form is not the same moon path')
    need(moon_k['c'] is True, 'the moon path is not closed')
    circles = [((c[0] + SHIFT[0], c[1] + SHIFT[1]), r) for c, r, _, _ in icon_circles()]
    ends = [(p[0] + SHIFT[0], p[1] + SHIFT[1]) for _, _, p0, p1 in icon_circles() for p in (p0, p1)]
    off = lambda p: min(abs(math.hypot(p[0] - c[0], p[1] - c[1]) - r) for c, r in circles)
    worst_v = max(off(v) for v in moon_k['v'])
    need(worst_v <= 0.01, 'a moon vertex is %.4f px off icon 07' % worst_v)
    for e in ends:
        need(any(math.hypot(v[0] - e[0], v[1] - e[1]) <= 0.01 for v in moon_k['v']), 'arc end %s is not a moon vertex' % (e,))
    worst_b = max(off(cubic(*s, t)) for s in segments(moon_k) for t in (0.25, 0.5, 0.75))
    need(worst_b <= 0.05, 'the moon bezier is %.4f px off icon 07' % worst_b)
    # geometry: the ring
    trk = by['track']['shapes'][0]['it'][0]
    need(trk['ty'] == 'el' and trk['p']['k'] == list(RING_C) and trk['s']['k'] == [2 * RING_R, 2 * RING_R], 'track ellipse')
    need(width('track') == width('fill-00'), 'track and fill widths differ')
    worst_r = 0.0
    for k in range(ARCS):
        seg = segments(by['fill-%02d' % k]['shapes'][0]['it'][0]['ks']['k'])
        need(len(seg) == 1 and by['fill-%02d' % k]['shapes'][0]['it'][0]['ks']['k']['c'] is False, 'fill-%02d is not one open cubic' % k)
        p0, _, _, p3 = seg[0]
        for t in (0, 0.25, 0.5, 0.75, 1):
            p = cubic(*seg[0], t)
            worst_r = max(worst_r, abs(math.hypot(p[0] - RING_C[0], p[1] - RING_C[1]) - RING_R))
        want0, want1 = (-90 + 12 * k), (-90 + 12 * (k + 1))
        got0 = math.degrees(math.atan2(p0[1] - RING_C[1], p0[0] - RING_C[0]))
        got1 = math.degrees(math.atan2(p3[1] - RING_C[1], p3[0] - RING_C[0]))
        need(abs((got0 - want0 + 180) % 360 - 180) < 0.01 and abs((got1 - want1 + 180) % 360 - 180) < 0.01,
             'fill-%02d does not span %d..%d degrees' % (k, want0, want1))
    need(worst_r <= 0.05, 'a ring arc is %.4f px off radius 25' % worst_r)
    # ink box
    pts = [cubic(*s, t / 50) for s in segments(moon_k) for t in range(51)]
    half_m = width('moon') / 2
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    box = [min(xs) - half_m, min(ys) - half_m, max(xs) + half_m, max(ys) + half_m]
    half_r = width('track') / 2
    rbox = [RING_C[0] - RING_R - half_r, RING_C[1] - RING_R - half_r, RING_C[0] + RING_R + half_r, RING_C[1] + RING_R + half_r]
    ink = [min(box[0], rbox[0]), min(box[1], rbox[1]), max(box[2], rbox[2]), max(box[3], rbox[3])]
    need(ink[0] >= 0 and ink[1] >= 0 and ink[2] <= 60 and ink[3] <= 60, 'ink %s leaves the canvas' % ink)
    t1, m1 = bands
    need(LOTTIE_Y + ink[1] >= t1 and LOTTIE_Y + ink[3] <= m1, 'ink rows %.1f..%.1f leave band M %d..%d' % (LOTTIE_Y + ink[1], LOTTIE_Y + ink[3], t1, m1))
    return {'types': sorted(types), 'moon_vertices': len(moon_k['v']), 'worst_vertex': worst_v, 'worst_bezier': worst_b,
            'worst_ring': worst_r, 'ink_rows': (LOTTIE_Y + ink[1], LOTTIE_Y + ink[3]), 'band_m': (t1, m1)}


def include_string():
    text = read(INC_PATH)
    need(text.isascii(), 'the include is not ASCII')
    need(not re.search(r'(?<![0-9A-Za-z_])0x', text), 'a hex token in the include')
    m = re.search(r'#define DND_LOTTIE_BYTES (\d+)u\n', text)
    need(m is not None, 'DND_LOTTIE_BYTES not found')
    body = re.search(r'static const char dnd_lottie_json\[DND_LOTTIE_BYTES \+ 1u\] =\n((?:"(?:[^"\\]|\\.)*"\n?)+);\n$', text)
    need(body is not None, 'dnd_lottie_json is not the expected C string array')
    parts = re.findall(r'"((?:[^"\\]|\\.)*)"', body.group(1))
    s = ''.join(parts)
    need(not re.search(r'\\[^"\\]', s), 'an escape other than \\" or \\\\')
    return int(m.group(1)), s.replace('\\"', '"').replace('\\\\', '\\')


def stock_types(zip_path):
    data = zipfile.ZipFile(zip_path).read('lotties.bin')
    need(data[:4] == b'RLOT', 'lotties.bin is not RLOT')
    _, count = struct.unpack_from('<HH', data, 4)
    for i in range(count):
        o = 16 + 64 * i
        name = data[o:o + 56].split(b'\0')[0]
        if (hashlib.sha256(name).hexdigest(), len(name)) == STOCK_ENTRY:
            off, size = struct.unpack_from('<II', data, o + 56)
            types = set()
            walk(json.loads(data[off:off + size]), lambda x: types.add(x['ty']) if isinstance(x.get('ty'), str) else None)
            return types
    raise Fail('the focus-mode entry is not in lotties.bin')


def self_check(doc, ramp, bands):
    def mutate(f):
        d = copy.deepcopy(doc)
        f(d)
        return d
    by = lambda d, nm: next(L for L in d['layers'] if L['nm'] == nm)
    cases = {
        'an animated property': lambda d: by(d, 'moon')['ks']['o'].update(a=1),
        'a colour off the ramp': lambda d: by(d, 'fill-03')['shapes'][0]['it'][1]['c'].update(k=[0, 0.5, 0, 1]),
        'a moved moon vertex': lambda d: by(d, 'moon')['shapes'][0]['it'][0]['ks']['k']['v'][1].__setitem__(0, by(d, 'moon')['shapes'][0]['it'][0]['ks']['k']['v'][1][0] + 0.2),
        'a wrong ip': lambda d: by(d, 'fill-10').update(ip=by(d, 'fill-10')['ip'] + 1),
        'a swapped track colour': lambda d: by(d, 'track')['shapes'][0]['it'][1]['c'].update(k=[0, 1, 0, 1]),
        'an extra shape type': lambda d: by(d, 'track')['shapes'][0]['it'][0].update(ty='rc'),
        'frame 0 shows the track': lambda d: by(d, 'track').update(ip=0),
    }
    refused = 0
    for name, f in cases.items():
        try:
            check(mutate(f), ramp, bands)
        except Fail:
            refused += 1
        else:
            raise Fail('self-check: %s was not refused' % name)
    return refused


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--stock', help='the stock ZIP (build.py --show stock-zip): cross-check the shape types with stock\'s entry')
    args = ap.parse_args()
    try:
        ramp, bands = tio_ui()
        text = read(JSON_PATH)
        doc = json.loads(text)
        info = check(doc, ramp, bands)
        n, s = include_string()
        need(s == text and n == len(text.encode('ascii')), 'the include is not the JSON byte for byte')
        r = subprocess.run([sys.executable, '-I', TOOL, '--check'], capture_output=True, text=True)
        need(r.returncode == 0, 'tools/dnd_lottie.py --check: ' + (r.stdout + r.stderr).strip())
        refused = self_check(doc, ramp, bands)
        stock = ''
        if args.stock:
            st = stock_types(args.stock)
            need(set(info['types']) <= st, 'shape types %s not all in stock\'s entry %s' % (info['types'], sorted(st)))
            stock = ', shape types a subset of stock\'s %s' % sorted(st)
    except Fail as e:
        print('FAIL dnd lottie: %s' % e)
        return 1
    print('PASS dnd lottie: %d bytes, %d layers, types %s, no animated property, ramp colours; frame 0 the moon alone, ring full at 81, '
          'off form from 84; moon = icon 07 (%d vertices, worst vertex %.4f px, worst bezier %.4f px), ring worst %.4f px; ink rows '
          '%.1f..%.1f inside band M %d..%d; include = JSON, --check OK; %d planted faults refused%s' % (
              len(text), LAYERS, info['types'], info['moon_vertices'], info['worst_vertex'], info['worst_bezier'], info['worst_ring'],
              info['ink_rows'][0], info['ink_rows'][1], info['band_m'][0], info['band_m'][1], refused, stock))
    return 0


if __name__ == '__main__':
    sys.exit(main())
