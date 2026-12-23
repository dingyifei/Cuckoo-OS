"""The board module's host test in the gate: board_v2_test.c, device form, and its pictures of a given record. Host only.

Builds tests/board_v2_test.c (which includes src/board-emu-v2/board.c and its parts) with the tree's own stock flags
(host_layout.py, which force-includes firmware_profile.h as build.py does), so it compiles exactly the device tree's
switches: TIO_BOARD 1, TIO_BOARD_STORE 1, TB_TRACE 0, TB_INJECT 0. It runs it once. That covers every board check,
including the failure events (board_v2_test_tmg23.inc: the latch, and each of the 13 event sites 161/1 to 166/1 reached
by its real failure path in the host model, each removal of a site failing a check), the guard's place in
the constructor, and the icon-text font moves and kept fonts. About 6 s on the build Mac. The emuOnly forms, the switch variants and the TB_INJECT twins are not run
here.

AddressSanitizer is on. UndefinedBehaviorSanitizer runs without its alignment check, because the host model reads stock
pointers at the 32-bit target's offsets (board.c reads a timer's user word at offset 12), which an 8-byte pointer on a
64-bit host does not meet. That is a property of the host model, not of the target.

--pictures DIR also keeps the test's pictures of the pages there, as 540 x 220 PGM files. The phone's test of its own picture
(ios-addon/tests/board_lens_test.c) compares with six of them.

Then the same program draws the pages of a record of this file (--render-record, board_v2_test_render.inc): Main and three
pages a side give seven pictures, the record without one of its tiles changes that page inside the tile's rectangle and
nothing else, and a record that the checker refuses is not drawn.

Usage: python3 -I firmware/tests/board_v2_host_test.py [--out DIR] [--pictures DIR]
"""
from pathlib import Path
import argparse, json, re, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
ROOT = FW.parent
ap = argparse.ArgumentParser()
ap.add_argument('--out', type=Path)
ap.add_argument('--pictures', type=Path)
args = ap.parse_args()
flags = subprocess.run([sys.executable, '-I', str(FW / 'tests/host_layout.py'), '--flags'], capture_output=True, text=True,
                       check=True, cwd=ROOT).stdout.split()
APPS = ('recorder', 'captions', 'assist', 'prompter', 'focus', 'navigate', 'music', 'camera', 'todo', 'memory', 'maps', 'myapps',
        'list')
FACTS = """lang en
time 2026-12-04 13:47:05
battery 80
link up
weather 18 1 Shanghai
todo Prepare slides
todo Pick up parcel
todo Pay rent
event 2026-12-04 14:30 2026-12-04 15:30 0 Design review
event 2026-12-04 16:00 2026-12-04 17:00 0 Dentist
event 2026-12-05 09:00 2026-12-05 10:00 1 Standup
"""


def tiles(rows, cols, first):
    return [['shortcut', i // cols, i % cols, 1, 1, APPS[(first + i) % len(APPS)]] for i in range(rows * cols)]


def pages_record():
    """Three pages a side, six of the seven grids, all block kinds but the count."""
    data = [['clock', 0, 0, 1, 1, 5], ['date', 0, 1, 1, 1, 0], ['battery', 0, 2, 1, 1, 0], ['weather', 1, 0, 1, 1, 0],
            ['todo1', 1, 1, 1, 1, 0], ['event', 1, 2, 1, 1, 0], ['action', 2, 0, 1, 1, 1], ['clock', 2, 1, 1, 1, 1],
            ['action', 2, 2, 1, 1, 2]]
    return {'left': [{'grid': '4x4', 'title': 4, 'status': 1, 'blocks': tiles(4, 4, 3)},
                     {'grid': '2x4', 'title': 1, 'status': 1, 'blocks': tiles(2, 4, 0)}, {'grid': '3x3', 'blocks': data}],
            'right': [{'grid': '1x2', 'title': 2, 'status': 1, 'blocks': [['todo_list', 0, 0, 1, 1, 0], ['sched_list', 0, 1, 1, 1, 0]]},
                      {'grid': '4x2', 'blocks': tiles(4, 2, 5)}, {'grid': '2x2', 'title': 3, 'status': 2, 'blocks': tiles(2, 2, 0)}]}


def render_record(exe, out, name, record, want=0):
    """Makes the record (None: the built-in one), draws it, and returns {page: (width, height, pixels)} and the lines of areas.txt."""
    folder = out / ('record-' + name)
    folder.mkdir(parents=True, exist_ok=True)
    for old in list(folder.glob('*.pgm')) + list(folder.glob('areas.txt')):
        old.unlink()
    (folder / 'facts.txt').write_text(FACTS)
    if record is not None:
        (folder / 'record.json').write_text(json.dumps(record))
        subprocess.run([sys.executable, '-I', str(FW / 'tools/board_record.py'), 'record', str(folder / 'record.json'), '-o',
                        str(folder / 'record.bin')], check=True, capture_output=True)
    given = 'builtin' if record is None else str(folder / 'record.bin')
    r = subprocess.run([str(exe), '--render-record', given, str(folder / 'facts.txt'), str(folder)],
                       capture_output=True, text=True)
    if r.returncode != want:
        sys.exit('FAIL board_v2_host_test: record %s: exit code %d, want %d\n%s' % (name, r.returncode, want, (r.stdout + r.stderr)[-2000:]))
    pages = {}
    for p in sorted(folder.glob('*.pgm')):
        head, w, h, top, pixels = re.fullmatch(rb'(P5)\n(\d+) (\d+)\n(\d+)\n(.*)', p.read_bytes(), re.S).groups()
        pages[p.stem] = (int(w), int(h), pixels)
    areas = folder / 'areas.txt'
    return pages, areas.read_text().splitlines() if areas.exists() else []


def changed(a, b):
    """The box (x0, y0, x1, y1) of the pixels that differ, or None."""
    w = a[0]
    at = [i for i, (p, q) in enumerate(zip(a[2], b[2])) if p != q]
    return (min(i % w for i in at), at[0] // w, max(i % w for i in at), at[-1] // w) if at else None


def check_render(exe, out):
    record = pages_record()
    full, areas = render_record(exe, out, 'full', record)
    bad = []
    if sorted(full) != ['l1', 'l2', 'l3', 'main', 'r1', 'r2', 'r3']:
        bad.append('pictures: %s' % ' '.join(sorted(full)))
    if any(p[:2] != (540, 220) or len(p[2]) != 540 * 220 or not any(p[2]) for p in full.values()):
        bad.append('a picture is empty or not 540 x 220')
    if len({p[2] for p in full.values()}) != len(full):
        bad.append('two pages have the same picture')
    if sum(l.startswith('l1 vector ') for l in areas) != 1:
        bad.append('the solid clock is not listed as a vector font: %s' % [l for l in areas if ' vector ' in l])
    if sum(' block ' in l for l in areas) != sum(len(p['blocks']) for p in record['left'] + record['right']):
        bad.append('areas.txt does not list every block')
    for page, index in (('l2', 5), ('l3', 15), ('r2', 2)):   # a named tile, the last icon of the 4x4 page, a wide tile
        fewer = json.loads(json.dumps(record))
        side = fewer['left'][3 - int(page[1])] if page[0] == 'l' else fewer['right'][int(page[1]) - 1]
        del side['blocks'][index]
        part, _ = render_record(exe, out, 'without-%s-%d' % (page, index), fewer)
        x, y, w, h = map(int, next(l for l in areas if l.startswith('%s block %d ' % (page, index))).split()[4:])
        for name in full:
            box = changed(full[name], part[name])
            if name != page and box:
                bad.append('%s changed at %s when %s lost block %d' % (name, box, page, index))
            if name == page and not (box and x <= box[0] and y <= box[1] and box[2] < x + w and box[3] < y + h):
                bad.append('%s without block %d: changed %s, its rectangle is %s' % (page, index, box, (x, y, w, h)))
    if sorted(render_record(exe, out, 'builtin', None)[0]) != ['l1', 'l2', 'main', 'r1', 'r2', 'r3']:
        bad.append('the built-in layout does not give its six pages')
    soon = dict(record, main={'soon': 200})
    if render_record(exe, out, 'refused', soon, want=2)[0]:
        bad.append('a refused record was drawn')
    if bad:
        sys.exit('FAIL board_v2_host_test: pictures of a record:\n' + '\n'.join(bad))


with tempfile.TemporaryDirectory(prefix='board-v2-') as tmp:
    out = args.out or Path(tmp)
    out.mkdir(parents=True, exist_ok=True)
    exe = out / 'board_v2_test'
    cc = ['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-g', '-fsanitize=address,undefined', '-fno-sanitize=alignment',
          '-fno-sanitize-recover=undefined', *flags, '-I', str(FW / 'src'), str(FW / 'tests/board_v2_test.c'),
          str(FW / 'src/common-v1/tio_text.c'), '-o', str(exe)]
    subprocess.run(cc, check=True, cwd=ROOT)
    if args.pictures:
        args.pictures.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(exe), *([str(args.pictures.resolve())] if args.pictures else [])], capture_output=True, text=True, cwd=ROOT)
    (out / 'board_v2_test.log').write_text(r.stdout + r.stderr)
    m = re.search(r'^board_v2_test: all (\d+) checks passed$', r.stdout, re.M)
    if r.returncode or not m or 'FAIL' in r.stdout:
        sys.stdout.write('\n'.join(l for l in r.stdout.splitlines() if 'FAIL' in l)[:4000] + '\n' + r.stderr[-2000:])
        sys.exit('FAIL board_v2_host_test: rc %d' % r.returncode)
    print('PASS board_v2_host_test: board_v2_test (device form, the tree flags) %s checks; the 13 failure-event sites by their real '
          'paths, the latch, the guard place, icon-text font moves and kept fonts' % m.group(1))
    check_render(exe, out)
    print('PASS board_v2_host_test: a record of six pages gives seven pictures, and one tile less changes its rectangle only')
