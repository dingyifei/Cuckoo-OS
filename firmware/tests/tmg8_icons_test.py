#!/usr/bin/env python3
"""Menu icon art: the committed headers are exactly what tools/encode_icons.py makes from the PNG masters.

Host only; standard library only; no device I/O. The SVG -> PNG step (rsvg-convert) is recorded in
assets/menu-icons/provenance.json and is deliberately not run here, so the result does not depend on a renderer version.
Run: python3 -I tests/tmg8_icons_test.py
"""
import json, os, re, sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import encode_icons as E

HEADER = os.path.join(ROOT, "src", "focus-v1", "focus_menu_icons.h")
ART = os.path.join(ROOT, "assets", "menu-icons")
failures = []


def check(cond, msg):
    if not cond:
        failures.append(msg)


committed = open(HEADER, "rb").read().decode("ascii")

# 1. Regeneration from the masters is byte-identical to the committed header.
regen = E.regenerate(os.path.join(ART, "png"))
check(regen == committed, "focus_menu_icons.h differs from the regeneration of assets/menu-icons/png "
      "(run: python3 -I tools/encode_icons.py)")
check(regen.encode("ascii") == open(HEADER, "rb").read(), "header bytes differ from the regeneration")

# 2. Budget: 16 x 1152 B, the same _Static_assert focus_menu.c carries.
packed = E.parse_header(committed)
check(len(packed) == 16 and all(len(p) == 1152 for p in packed), "header is not 16 x 1152 B")
check(sum(map(len, packed)) == 18432, "artwork budget is not 18432 B")
src = open(os.path.join(ROOT, "src", "focus-v1", "focus_menu.c")).read()
check("_Static_assert(sizeof fm_icon4==18432" in src, "focus_menu.c artwork budget assert changed")

# 3. Format: even pixel is the high nibble, odd the low nibble; level = nibble*17 round-trips the masters.
for i, name in enumerate(E.NAMES):
    lv = E.read_png_levels(os.path.join(ART, "png", "%02d-%s.png" % (i, name)))
    dec = [((packed[i][p // 2] >> (0 if p % 2 else 4)) & 15) * 17 for p in range(2304)]
    check(all(d == l // 17 * 17 for d, l in zip(dec, lv)), "icon %d: nibble layout does not match its master" % i)
    check(max(dec) == 255, "icon %d never reaches full level" % i)
    check(sum(1 for d in dec if d) >= 100, "icon %d is almost empty" % i)
    check(all(dec[p] == 0 for p in (0, 47, 2256, 2303)), "icon %d lights a corner pixel" % i)

# 4. Masters and sources pair up one to one, in menu order, and provenance.json records how each was made.
svgs = sorted(os.listdir(os.path.join(ART, "svg")))
pngs = sorted(os.listdir(os.path.join(ART, "png")))
want = ["%02d-%s" % (i, n) for i, n in enumerate(E.NAMES)]
check([s[:-4] for s in svgs] == want and all(s.endswith(".svg") for s in svgs), "svg set is not the 16 menu icons")
check([p[:-4] for p in pngs] == want and all(p.endswith(".png") for p in pngs), "png set is not the 16 menu icons")
for s in svgs:
    check('viewBox="0 0 48 48"' in open(os.path.join(ART, "svg", s)).read(), s + ": viewBox is not 0 0 48 48")
prov = json.load(open(os.path.join(ART, "provenance.json")))
check(re.fullmatch(r"rsvg-convert version \d+\.\d+\.\d+", prov.get("renderer", "")) is not None, "provenance.json does not record the rsvg-convert version")
check(prov.get("rasterise") == "rsvg-convert -w 48 -h 48 -b black", "provenance.json does not record the rasterise command")
check(sorted(f for m in prov.get("masters", []) for f in m["files"]) == want, "provenance.json does not list each master once")

tiles = prov.get("tiles", {})
check(tiles.get("rasterise") == "rsvg-convert -w 68 -h 68 -b black" and re.fullmatch(r"\d+\.\d+\.\d+", tiles.get("rsvg-convert", "")) is not None,
      "provenance.json does not record how the 68 px masters were made")

# 5. A damaged master is caught: flipping one pixel changes the regenerated header.
bad = list(E.read_png_levels(os.path.join(ART, "png", "00-recorder.png")))
bad[24 * 48 + 24] = 255 - bad[24 * 48 + 24]
check(E.encode(bad) != packed[0], "encoder ignores a changed pixel")

# 6. Brightness as the grid draws a tile of ours (focus_menu.c icon(): nearest neighbour, a canvas of 28 or 32 px, 2 px smaller without the
#    focus): the mean of level^2.2 over the brightest 25x25 px is at most 0.45 with the focus and 0.20 without it (docs/design-system, rule 8).
def peak(lit, side):
    return max(sum(sum(lit[(y + j) * side + x:(y + j) * side + x + 25]) for j in range(25)) / 625
               for y in range(side - 24) for x in range(side - 24))


def grid(p, canvas, focused):
    size, gain = (canvas, 255) if focused else (canvas - 2, 0x77)
    pad, lit = (canvas - size) // 2, [0.0] * (canvas * canvas)
    for y in range(size):
        for x in range(size):
            pos = (y * 48 // size) * 48 + x * 48 // size
            g = (p[pos // 2] >> (0 if pos % 2 else 4)) & 15
            lit[(y + pad) * canvas + x + pad] = (g * 17 * gain // 255 / 255.0) ** 2.2
    return lit


for i, name in enumerate(E.NAMES):
    for canvas in (28, 32):
        for focused, limit in ((True, 0.45), (False, 0.20)):
            got = peak(grid(packed[i], canvas, focused), canvas)
            check(got <= limit, "icon %d (%s) at %d px, %s: brightest square %.3f, limit %.2f"
                  % (i, name, canvas, "focused" if focused else "unfocused", got, limit))

# 7. The pictures for stock's own tiles (tile_art.h): from the 68 px masters byte for byte; 16 greens with the shade in alpha, then the
#    pixels, the left one in the high half; a black edge, so that nothing is cut; and under the same limit, at full size and brightness.
tile_text = open(os.path.join(ROOT, "src", "focus-v1", "tile_art.h"), "rb").read().decode("ascii")
check(E.regenerate_tiles(os.path.join(ART, "png68")) == tile_text, "tile_art.h differs from the regeneration of assets/menu-icons/png68 "
      "(run: python3 -I tools/encode_icons.py)")
for i, p in enumerate(E.parse_tile_header(tile_text)):
    name = "%02d-%s" % (i, E.NAMES[i])
    levels = [17 * (p[64 + at // 2] >> (0 if at % 2 else 4) & 15) for at in range(68 * 68)]
    check(len(p) == 2376 and [tuple(p[4 * n:4 * n + 4]) for n in range(16)] == [(0, 255, 0, 17 * n) for n in range(16)], name + ": palette")
    check(levels == [lv // 17 * 17 for lv in E.read_png_levels(os.path.join(ART, "png68", name + ".png"), 68)], name + ": pixels")
    check(max(levels) == 255, name + " never reaches full level at 68 px")
    check(not any(levels[at] for at in range(68 * 68) if at // 68 in (0, 67) or at % 68 in (0, 67)), name + " touches the edge at 68 px")
    got = peak([(lv / 255.0) ** 2.2 for lv in levels], 68)
    check(got <= 0.45, "%s at 68 px: brightest square %.3f, limit 0.45" % (name, got))

if failures:
    print("\n".join("FAIL: " + f for f in failures))
    sys.exit(1)
print("PASS: tmg8 icons (16 x 1152 B and 16 x 2376 B, regeneration from the PNG masters is byte-identical)")
