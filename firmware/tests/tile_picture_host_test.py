"""Stock's tile pictures shrunk into the menu's grey canvas (src/focus-v1/tile_picture.h), against a second writing here.

The C goes from an output pixel to the picture's pixels. This file goes the other way: each pixel of the picture, by its
centre, belongs to one output pixel. Both must give the same bytes for the twelve launcher_applist_image_* pictures of the
stock ZIP (read from it, never stored or printed) and for made-up ones: wide, tall, odd, with a longer row than needed,
and smaller than the canvas, in both canvas sizes of the grid. One pixel on each side of the canvas stays black.
All twelve must be 68x68 pictures of 2376 bytes: menu10.c m8_hook_tile puts ours, of that size, in their place.

  python3 -I firmware/tests/tile_picture_host_test.py --stock <the tree's stock ZIP> [--out <dir>]
"""
from fractions import Fraction
from pathlib import Path
import argparse, math, random, struct, subprocess, tempfile, zipfile

FW = Path(__file__).resolve().parents[1]
PREFIX = b'launcher_applist_image_'
HALF = Fraction(1, 2)
MARGIN = 1


def stock_pictures(stock):
    """name -> (w, h, stride, palette and rows) of stock's tile pictures; images.bin: 16 bytes, then 64 bytes per picture."""
    with zipfile.ZipFile(stock) as z:
        b = z.read('images.bin')
    found = {}
    for i in range(struct.unpack_from('<H', b, 6)[0]):
        entry = 16 + 64 * i
        name = b[entry:entry + 48].split(b'\0')[0]
        offset, size, fmt, w, h, stride = struct.unpack_from('<IIHHHH', b, entry + 48)
        if name.startswith(PREFIX):
            assert fmt == 9, '%s: format %d, want I4' % (name.decode(), fmt)
            assert (w, h, stride, size) == (68, 68, 34, 2376), '%s: not the kind and size of our own pictures for these tiles (tile_art.h)' % name.decode()
            found[name.decode()] = (w, h, stride, b[offset:offset + size])
    assert len(found) == 12, 'want 12 tile pictures in images.bin, found %d' % len(found)
    return found


def made_up(w, h, stride, seed):
    r = random.Random(seed)
    return w, h, stride, bytes(r.randrange(256) for _ in range(64 + stride * h))


def shrink(picture, canvas):
    w, h, stride, data = picture
    size = canvas - 2 * MARGIN
    side = max(w, h)
    step = Fraction(side, size)
    owner = [math.ceil((i + HALF) / step) - 1 for i in range(side)]
    takes = [[i for i in range(side) if owner[i] == k] or [int((k + HALF) * step)] for k in range(size)]
    square = [[0] * side for _ in range(side)]
    for y in range(h):
        for x in range(w):
            pair = data[64 + y * stride + x // 2]
            colour = data[4 * (pair & 15 if x % 2 else pair >> 4):][:4]
            square[y + (side - h) // 2][x + (side - w) // 2] = math.floor(Fraction(colour[1] * colour[3], 255) + HALF)
    out = bytearray(canvas * MARGIN)
    for rows in takes:
        out += bytes(MARGIN)
        for columns in takes:
            values = [square[y][x] for y in rows for x in columns]
            out.append(math.floor(Fraction(sum(values), len(values)) + HALF))
        out += bytes(MARGIN)
    return bytes(out + bytes(canvas * MARGIN))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--stock', type=Path, required=True)
    parser.add_argument('--out', type=Path)
    a = parser.parse_args()
    pictures = stock_pictures(a.stock)
    for i, shape in enumerate(((32, 32, 16), (45, 20, 23), (20, 45, 10), (67, 33, 40), (7, 3, 4), (1, 1, 1), (29, 28, 15), (110, 98, 55))):
        pictures['made up %dx%d, %d a row' % shape] = made_up(*shape, i)
    cases = [(name, picture, size) for name, picture in pictures.items() for size in (28, 32)]
    with tempfile.TemporaryDirectory(prefix='tile-picture-') as tmp:
        out = a.out or Path(tmp)
        out.mkdir(parents=True, exist_ok=True)
        (Path(tmp) / 'in').write_bytes(b''.join(struct.pack('<5I', *p[:3], len(p[3]), size) + p[3] for _n, p, size in cases))
        subprocess.run(['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined',
                        '-fno-sanitize-recover=undefined', '-I', str(FW / 'src'), str(FW / 'tests/tile_picture_test.c'),
                        '-o', str(out / 'tile_picture_test')], check=True)
        subprocess.run([str(out / 'tile_picture_test'), str(Path(tmp) / 'in'), str(Path(tmp) / 'out')], check=True)
        got = (Path(tmp) / 'out').read_bytes()
    at = 0
    for name, picture, size in cases:
        assert got[at:at + size * size] == shrink(picture, size), '%s at %d: the C and this file differ' % (name, size)
        at += size * size
    assert at == len(got)
    print('PASS tile pictures: 12 stock and %d made-up pictures, at 26 and 30 px in canvases of 28 and 32, the same from both writings' % (len(pictures) - 12))


if __name__ == '__main__':
    main()
