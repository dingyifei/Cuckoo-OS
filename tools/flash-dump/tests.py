#!/usr/bin/env python3
"""Tests of check_backup.py: each of its four results, on images made here. Run: python3 -I tools/flash-dump/tests.py"""
from pathlib import Path
import contextlib
import hashlib
import io
import json
import struct
import sys
import tempfile
import zipfile
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_backup as C
from littlefs_read import Image, LittlefsError, crc
BLOCK, COUNT, PAGE = 131072, 144, 2048


def build(files):
    """A littlefs image with `files` at the root: one commit in block 0, contents as block lists from block 2."""
    out, free = bytearray(b'\xff' * BLOCK * COUNT), 2
    tags = [(0x401, 0, b''), (0x0ff, 0, b'littlefs'), (0x201, 0, struct.pack('<6I', 0x20000, BLOCK, COUNT, 128, 0x7fffffff, 1022))]
    for i, (name, data) in enumerate(sorted(files.items()), 1):
        at, n, prev = 0, 0, []
        while at < len(data):
            links = (n & -n).bit_length() if n else 0
            head = b''.join(struct.pack('<I', prev[n - (1 << k)]) for k in range(links))
            part = data[at:at + BLOCK - len(head)]
            out[free * BLOCK:free * BLOCK + len(head) + len(part)] = head + part
            prev.append(free)
            at, n, free = at + len(part), n + 1, free + 1
        tags += [(0x401, i, b''), (0x001, i, name.encode()), (0x202, i, struct.pack('<II', prev[-1] if prev else 0xffffffff, len(data)))]
    raw, prior = bytearray(struct.pack('<I', 1)), 0xffffffff
    for kind, ident, body in tags:
        tag = kind << 20 | ident << 10 | len(body)
        raw += struct.pack('>I', tag ^ prior) + body
        prior = tag
    raw += struct.pack('>I', (0x500 << 20 | 0x3ff << 10 | 4) ^ prior)
    raw += struct.pack('<I', crc(0xffffffff, raw))
    out[:len(raw)] = raw
    return bytes(out)


def package(seed=b'a'):
    sizes = {'nuttx_ap.bin': 700001, 'nuttx_bth.bin': 131072, 'nuttx_ota.bin': 5000, 'smf.json': 33, 'images.bin': 99}
    z = {n: (hashlib.sha256(seed + n.encode()).digest() * (s // 32 + 1))[:s] for n, s in sizes.items()}
    z[C.MANIFEST] = json.dumps([{'Name': n, 'Size': len(b), 'Md5': hashlib.md5(b).hexdigest(), 'BurnMode': 3 if n == 'images.bin' else 2 if n == 'smf.json' else 1}
                                for n, b in z.items()]).encode()
    return z


def dump(folder, image, lost=(), drop=None, change=None):
    """What the phone saves for region 6: the image and its manifest rows. drop: a part that is missing."""
    rows = {}
    for at in range(0, len(image), C.SEGMENT):
        n = min(C.SEGMENT, len(image) - at)
        pages = [p for p in lost if at <= p * PAGE < at + n]
        if at != drop:
            rows['6:%x' % at] = {'region': 6, 'offset': at, 'length': n, 'state': 'ok', 'sha256': C.sha(image[at:at + n]), 'lost': len(pages), 'lostPages': pages[:8]}
    rows['1:0'] = {'region': 1, 'offset': 0, 'length': BLOCK, 'state': 'ok'}
    folder.mkdir()
    (folder / 'manifest.json').write_text(json.dumps({'segments': rows}))
    if change is not None:
        image = image[:change] + bytes([image[change] ^ 1]) + image[change + 1:]
    (folder / 'region-06.img').write_bytes(image)


def main():
    n = 0
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        good = package()
        with zipfile.ZipFile(t / 'fw.zip', 'w') as z:
            for k, v in good.items():
                z.writestr(k, v)
        files = {k: v for k, v in good.items() if k != 'images.bin'}

        def expect(want, text, image, **kw):
            nonlocal n
            n += 1
            dump(t / str(n), image, **kw)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                got = C.main([str(t / str(n)), '--zip', str(t / 'fw.zip')])
            said = out.getvalue()
            assert got == want and said.rstrip().endswith('RESULT: ' + C.NAMES[want]) and text in said, (n, C.NAMES[got], C.NAMES[want], said)
        without = lambda name: {k: v for k, v in files.items() if k != name}
        flip = lambda b, at: b[:at] + bytes([b[at] ^ 1]) + b[at + 1:]
        whole = build(files)
        expect(0, 'nuttx_ap.bin: equal', whole)
        expect(0, 'other.txt', build({**files, 'other.txt': b'x'}))                       # more files do no harm
        expect(1, 'nuttx_bth.bin: missing', build(without('nuttx_bth.bin')))
        expect(1, 'no OtaFileInfo.json', build(without(C.MANIFEST)))                      # stock writes the manifest last
        expect(1, "nuttx_ap.bin: not the ZIP's bytes", build({**files, 'nuttx_ap.bin': flip(files['nuttx_ap.bin'], 400000)}))
        expect(1, '(699999 of 700001 bytes', build({**files, 'nuttx_ap.bin': files['nuttx_ap.bin'][:-2]}))
        no_installer = json.dumps([r for r in json.loads(files[C.MANIFEST]) if r['Name'] != C.INSTALLER]).encode()
        expect(1, 'does not list nuttx_ota.bin', build({**files, C.MANIFEST: no_installer}))
        expect(1, 'does not parse', build({**files, C.MANIFEST: b'{'}))
        other = {k: v for k, v in package(b'b').items() if k != 'images.bin'}
        expect(1, 'a whole backup of another package', build(other))
        expect(1, 'all 4 listed files are there with the right size and MD5', build(other))
        expect(1, 'not right: smf.json', build({**files, 'smf.json': b'?'}))
        with zipfile.ZipFile(t / 'other.zip', 'w') as z:
            for k, v in package(b'b').items():
                z.writestr(k, v)
        dump(t / 'two', build(other))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            assert C.main([str(t / 'two'), '--zip', str(t / 'fw.zip'), '--zip', str(t / 'other.zip')]) == 1   # the expected ZIP decides
        assert 'the backup holds: other.zip' in out.getvalue(), out.getvalue()
        expect(2, 'never written', b'\xff' * len(whole))
        expect(2, 'none of the members', build({}))
        expect(2, 'none of the members', build({'note.txt': b'hello'}))
        # What the dump does not show is a read error, never "absent" or "incomplete".
        ap = whole.index(files['nuttx_ap.bin'][:4096]) // PAGE
        expect(3, 'unreadable pages', whole, lost=[ap])
        expect(3, "file system's own records", whole, lost=[0])
        expect(3, 'could not be read', b'\xff' * len(whole), lost=[5])
        expect(0, 'nuttx_ap.bin: equal', whole, lost=[len(whole) // PAGE - 1])             # an unreadable page in free space
        expect(3, 'no part at 0x200000', whole, drop=0x200000)
        expect(3, 'not the one the phone received', whole, change=0x200010)
        expect(3, 'cannot be read', flip(whole, 40))
        (t / 'empty').mkdir()
        with contextlib.redirect_stdout(io.StringIO()):
            assert C.main([str(t / 'empty'), '--zip', str(t / 'fw.zip')]) == 3
        # Damaged images end in a LittlefsError or a listing, never in another exception or a loop.
        head = bytearray(whole)
        for i in range(300):
            at = (i * 2654435761 >> 7) % 400
            bad = bytes(head[:at]) + bytes([head[at] ^ (1 + i % 255)]) + bytes(head[at + 1:])
            try:
                fs = Image(bad)
                [fs.content(f) for f in fs.files]
            except LittlefsError:
                pass
    print('flash-dump backup check: PASS (%d dumps, 4 results, 300 damaged images)' % n)


if __name__ == '__main__':
    main()
