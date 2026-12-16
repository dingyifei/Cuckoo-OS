#!/usr/bin/env python3
"""Tests of check_resource.py, on images made here. Run: python3 -I tools/flash-dump/tests_resource.py"""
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
import check_resource as R
import tests as T
A, B, SEG, PAGE = 'a' * 64, 'b' * 64, R.SEGMENT, R.PAGE


def image(files):
    T.COUNT, was = 80, T.COUNT
    try:
        return T.build(files)
    finally:
        T.COUNT = was


def package(path, controller, **changes):
    z = T.package()
    z[R.NAME] = controller
    rows = json.loads(z[R.MANIFEST]) + [{'Name': R.NAME, 'Size': len(controller), 'Md5': hashlib.md5(controller).hexdigest(), 'BurnMode': 3}]
    z.update({R.MANIFEST: json.dumps(rows).encode()}, **changes)
    with zipfile.ZipFile(path, 'w') as f:
        for k, v in z.items():
            if v is not None:
                f.writestr(k, v)


def names(files):
    return {'/' + k: len(v) for k, v in files.items()}


def copy(folder, a, b, used, standby, nor=None, lost=(), drop=(), edit=None, listing=None):
    """The folder the phone shares. used, standby: what the glasses list under the two mount points. nor: the selector word. lost: (region, page)."""
    folder.mkdir()
    rows = {}
    text = listing if listing is not None else '\n'.join(['TIO-DUMP-INVENTORY 1', 'd /mnt/nand_resource', 'd /mnt/nand_resource_backup'] + ['f %d /mnt/nand_resource%s' % (n, p) for p, n in used.items()]
                                                   + ['f %d /mnt/nand_resource_backup%s' % (n, p) for p, n in standby.items()] + ['end']) + '\n'
    (folder / 'region-00-inventory.txt').write_text(text)
    rows['0.0'] = {'region': 0, 'offset': 0, 'length': len(text), 'sha256': R.sha(text.encode()), 'lost': 0, 'lostPages': []}
    regions = {3: a, 4: b}
    if nor is not None:
        regions[7] = b'\0' * R.WORD + struct.pack('<I', nor) + b'\xff' * (SEG - R.WORD - 4)
    for n, data in regions.items():
        (folder / ('region-%02d.img' % n)).write_bytes(data)
        for at in range(0, len(data), SEG):
            pages = [p for r, p in lost if r == n and at <= p * PAGE < at + SEG]
            if (n, at) not in drop:
                rows['%d.%x' % (n, at)] = {'region': n, 'offset': at, 'length': SEG, 'sha256': R.sha(data[at:at + SEG]), 'lost': len(pages), 'lostPages': pages[:8]}
    for r in rows.values():
        r.update(state='ok', build=A, at=1765800000)
    record = {'build': A, 'firmware': 'TMG26', 'segments': rows}
    if edit:
        edit(record)
    (folder / 'manifest.json').write_text(json.dumps(record))


def main():
    n = 0
    with tempfile.TemporaryDirectory() as t:
        t = Path(t)
        old, new = ((hashlib.sha256(x).digest() * 20000)[:size] for x, size in ((b'old', 632384), (b'new', 613996)))
        package(t / 'old.zip', old)
        package(t / 'new.zip', new)
        fa, fb = {R.NAME: old, 'images.bin': b'1' * 300000}, {R.NAME: new, 'images.bin': b'2' * 400000}
        la, lb, ia, ib = names(fa), names(fb), image(fa), image(fb)
        twin = {**fa, 'images.bin': b'3' * 300000}                                        # the same names and sizes as A, other bytes
        blank = b'\xff' * R.BYTES

        def expect(want, text, a=ia, b=ib, used=la, standby=lb, zips=('old.zip', 'new.zip'), **kw):
            nonlocal n
            n += 1
            copy(t / str(n), a, b, used, standby, **kw)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                got = R.main([str(t / str(n))] + [x for z in zips for x in ('--zip', str(t / z))])
            said = out.getvalue()
            last = 'RESULT: none' if want == 5 else 'RESULT: ' + R.SAID[want]
            assert got == want and text in said and said.rstrip().splitlines()[-1].startswith(last), (n, got, want, text, said)
            assert sum(x.startswith('RESULT') for x in said.splitlines()) == 1, (n, said)
        # Both areas filled: by the list alone, by the NOR word too, and with A and B swapped.
        for nor in (None, 0xffffffff, 0, 0x5a5a5a5b):                                     # every value but one means A
            expect(0, 'in use: area A (region 3)', nor=nor)
            expect(1, 'in use: area A (region 3)', nor=nor, zips=('new.zip', 'old.zip'))
        expect(0, 'NOR word at 0x188044: not in this copy')
        expect(0, 'NOR word at 0x188044: 0xffffffff, area A in use', nor=0xffffffff)
        expect(0, 'area B (region 4): 2 files, bt_controller.bin 613996 bytes, sha256 %s, that of new.zip' % R.sha(new))
        expect(0, 'of none of the ZIPs given', zips=('old.zip',))
        for nor in (None, R.IS_B):
            expect(1, 'in use: area B (region 4)', used=lb, standby=la, nor=nor)          # B in use with the other version's file
            expect(0, 'in use: area B (region 4)', a=ib, b=ia, nor=nor)
        expect(1, 'NOR word at 0x188044: 0x5a5a5a5a, area B in use', used=lb, standby=la, nor=R.IS_B)
        # Signs that disagree, or a list that fits neither way, are not decided.
        expect(3, 'the NOR word and the list of files disagree', nor=R.IS_B)
        expect(3, 'the NOR word and the list of files disagree', used=lb, standby=la, nor=0xffffffff)
        expect(3, 'fits neither way', used={**la, '/more.bin': 1})
        expect(3, 'fits neither way', standby={**lb, '/more.bin': 1}, nor=0xffffffff)
        # Area B blank, as it came from the factory or formatted by the glasses.
        for b in (blank, image({})):
            expect(0, 'in use: area A', b=b, standby={})
            expect(0, 'in use: area A', b=b, standby={}, nor=0xffffffff)
        expect(0, 'area B (region 4): 0 files, never written', b=blank, standby={})
        expect(1, 'area A (region 3): 0 files, never written', a=blank, used={}, nor=0)
        # The same files in both: which one is in use stays open without the NOR word. The result must not depend on it.
        expect(0, "in use: can't tell which area, the result is for both", b=ia, standby=la)
        expect(0, 'in use: area B', b=ia, standby=la, nor=R.IS_B)
        expect(0, 'fits both ways', b=image(twin), standby=la)
        bad = {**fa, R.NAME: old[:300000] + bytes([old[300000] ^ 1]) + old[300001:]}      # one byte, the size stays
        expect(3, 'right with one area in use and wrong with the other', b=image(bad), standby=la)
        expect(0, 'in use: area A', b=image(bad), standby=la, nor=0xffffffff)
        expect(1, 'in use: area B', b=image(bad), standby=la, nor=R.IS_B)
        expect(1, 'the result is for both', a=image(bad), b=image(bad), standby=la)
        # One changed byte, a damaged file, none at all, in the area in use.
        for nor in (None, 0xffffffff):
            expect(1, 'of none of the ZIPs given', a=image(bad), nor=nor)
            top = struct.unpack('<II', R.Image(ia).files['/' + R.NAME][1])[0]             # the file's last block, index 4: three back pointers
            for k in range(3):
                at = top * T.BLOCK + 4 * k
                expect(1, 'bt_controller.bin is damaged', a=ia[:at] + struct.pack('<I', 70) + ia[at + 4:], nor=nor)
            none = {'images.bin': fa['images.bin']}
            expect(1, 'no bt_controller.bin', a=image(none), used=names(none), nor=nor)
            # A damaged area: its file system does not open. In use: not shown. Standby: the other one is still certain.
            broken = ia[:40] + bytes([ia[40] ^ 1]) + ia[41:]
            expect(3, 'area A is not shown by the copy', a=broken, nor=nor)
            expect(0, 'in use: area A', b=broken, nor=nor)
            # Unreadable pages: in the file, in the records, elsewhere, and more of them than the glasses name.
            page = ia.index(old[300000:302048]) // PAGE
            expect(3, 'unreadable pages in bt_controller.bin', lost=[(3, page)], nor=nor)
            expect(3, 'area A is not shown by the copy', lost=[(3, 0)], nor=nor)
            expect(0, 'in use: area A', lost=[(3, 5000), (4, 0)], nor=nor)
            expect(3, "can't tell", lost=[(3, p) for p in range(1015, 1024)], nor=nor)
            # What is wrong with the copy itself.
            expect(3, 'part at 0x800000: not in the copy', drop=[(3, 0x800000)], nor=nor)
            expect(0, 'part at 0x800000: not in the copy', drop=[(4, 0x800000)], nor=nor)
            expect(3, 'part at 0x0: not in the copy', edit=lambda m: m['segments']['3.0'].update(length=SEG // 2), nor=nor)
            expect(3, 'changed after this copy began', edit=lambda m: m.update(outdated=True), nor=nor)
            expect(3, 'saw other firmware on the glasses', edit=lambda m: m.update(otherFirmware=True), nor=nor)
            expect(3, 'does not name the firmware', edit=lambda m: m.pop('build'), nor=nor)
            for key in ('0.0', '3.0', '4.800000') + (('7.0',) if nor else ()):
                expect(3, 'firmware', edit=lambda m: m['segments'][key].update(build=B), nor=nor)
            expect(3, 'not the one the phone received', edit=lambda m: m['segments']['3.0'].update(sha256=B), nor=nor)
            expect(3, 'list of files is not the one', edit=lambda m: m['segments']['0.0'].update(sha256=B), nor=nor)
            expect(3, 'unreadable pages are not counted', edit=lambda m: m['segments']['3.0'].pop('lost'), nor=nor)
            expect(3, 'not whole', listing='TIO-DUMP-INVENTORY 1\ntruncated\n', nor=nor)
            expect(3, 'has no size', listing='TIO-DUMP-INVENTORY 1\nf ? /mnt/nand_resource/x\nend\n', nor=nor)
            expect(3, 'could not open', listing='TIO-DUMP-INVENTORY 1\nx /mnt/nand_resource_backup\nend\n', nor=nor)
        expect(3, 'not the one the phone received', edit=lambda m: m['segments']['7.0'].update(sha256=B), nor=0)
        expect(3, 'the NOR part has unreadable pages', lost=[(7, 3)], nor=0)
        # An error that nobody thought of is no answer, and a label from the copy cannot add a line that looks like the result.
        for odd in (lambda m: m['segments']['3.0'].update(offset=[0]), lambda m: m['segments']['0.0'].update(at=1e30)):
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                expect(3, 'an unexpected error of this tool', edit=odd)
            assert 'Traceback' in err.getvalue()
        expect(0, 'firmware: x', edit=lambda m: m.update(firmware='x\nRESULT: WRONG'))
        # ZIPs that cannot be used, and wrong arguments.
        package(t / 'without.zip', old, **{R.NAME: None})
        package(t / 'other.zip', old, **{R.NAME: new})
        (t / 'text.zip').write_text('x')
        for z in ('absent.zip', 'text.zip', 'without.zip', 'other.zip'):
            expect(5, 'the ZIP ' + z, zips=(z,))
            expect(5, 'the ZIP ' + z, zips=('old.zip', z))
        for arguments in (['--help'], [], [str(t / '1')]):
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                assert R.main(arguments) == 4
    print('flash-dump resource check: PASS (%d copies, 3 results)' % n)


if __name__ == '__main__':
    main()
