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
import time
import zipfile
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_backup as C
from littlefs_read import Image, LittlefsError, crc
BLOCK, COUNT, PAGE, DELETE = 131072, 144, 2048, 0x4ff


def log(commits, revision=1):
    """A metadata block. Each commit ends on a page of its own, as on the glasses: CRC tags fill the rest of its last page."""
    raw, prior, start = bytearray(struct.pack('<I', revision)), 0xffffffff, 0

    def put(kind, ident, size, body):
        nonlocal prior
        tag = kind << 20 | ident << 10 | size
        raw.extend(struct.pack('>I', tag ^ prior) + body)
        prior = tag
    for tags in commits:
        for kind, ident, body in tags:
            put(kind, ident, 0x3ff if kind == DELETE else len(body), body)
        left = -len(raw) % PAGE
        left += PAGE if left < 8 else 0
        while left:
            size = left - 4 if left < 1012 else 1000                                      # never less than 8 bytes left over
            tag = 0x500 << 20 | 0x3ff << 10 | size
            put(0x500, 0x3ff, size, struct.pack('<I', crc(0xffffffff, raw[start:] + struct.pack('>I', tag ^ prior))) + b'\xff' * (size - 4))
            start, left = len(raw), left - 4 - size
    return bytes(raw)


def build(files, revision=1):
    """A littlefs image with `files` at the root: one commit in block 0, contents as block lists from block 2."""
    out, tags = contents(files)
    return relog(out, log([tags], revision))


def relog(image, first, second=b''):
    """The image with these metadata logs in blocks 0 and 1."""
    return first.ljust(BLOCK, b'\xff') + second.ljust(BLOCK, b'\xff') + bytes(image[2 * BLOCK:])


def lose(image, *pages):
    """The image as the glasses send it when these pages cannot be read: zeros in their place."""
    for p in pages:
        image = image[:p * PAGE] + bytes(PAGE) + image[(p + 1) * PAGE:]
    return image


def contents(files):
    """(image without metadata, the tags of its root folder)"""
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
    return bytes(out), tags


def package(seed=b'a'):
    sizes = {'nuttx_ap.bin': 700001, 'nuttx_bth.bin': 131072, 'nuttx_ota.bin': 5000, 'smf.json': 33, 'images.bin': 99}
    z = {n: (hashlib.sha256(seed + n.encode()).digest() * (s // 32 + 1))[:s] for n, s in sizes.items()}
    z[C.MANIFEST] = json.dumps([{'Name': n, 'Size': len(b), 'Md5': hashlib.md5(b).hexdigest(), 'BurnMode': 3 if n == 'images.bin' else 2 if n == 'smf.json' else 1}
                                for n, b in z.items()]).encode()
    return z


def dump(folder, image, lost=(), drop=None, change=None, builds=('a' * 64,) * 3, flag=None, edit=None):
    """What the phone saves for region 6: the image and its manifest rows. drop: a part that is missing.
    builds: the firmware of the copy, its file list and the parts of region 6 from 0xe00000 on; None: a manifest without any.
    flag: the phone marked the copy outdated. edit: a last change to the manifest."""
    rows = {}
    for at in range(0, len(image), C.SEGMENT):
        n = min(C.SEGMENT, len(image) - at)
        pages = [p for p in lost if at <= p * PAGE < at + n]
        if at != drop:
            rows['6:%x' % at] = {'region': 6, 'offset': at, 'length': n, 'state': 'ok', 'sha256': C.sha(image[at:at + n]), 'lost': len(pages), 'lostPages': pages[:8]}
    rows['1:0'] = {'region': 1, 'offset': 0, 'length': BLOCK, 'state': 'ok'}
    rows['0.0'] = {'region': 0, 'offset': 0, 'length': 3000, 'state': 'ok'}
    record = {'segments': rows}
    for i, r in enumerate(rows.values()):
        r['at'] = 1765800000 + 60 * i
        if builds:
            r['build'] = builds[1] if r['region'] == 0 else builds[2] if r['offset'] >= 0xe00000 else builds[0]
    if builds:
        record.update(build=builds[0], firmware='TMG26')
    if flag:
        record['outdated'] = True
    if edit:
        edit(record)
    folder.mkdir()
    (folder / 'manifest.json').write_text(json.dumps(record))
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

        def expect(want, text, image, zip='fw.zip', **kw):
            nonlocal n
            n += 1
            dump(t / str(n), image, **kw)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                got = C.main([str(t / str(n)), '--zip', str(t / zip)])
            said = out.getvalue()
            assert got == want and said.rstrip().endswith('RESULT: ' + C.NAMES[want]) and text in said, (n, C.NAMES[got], C.NAMES[want], said)
            assert sum(x.startswith('RESULT') for x in said.splitlines()) == 1, (n, said)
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
        # The backup's manifest must be the ZIP's, byte for byte, also when every member is right: the installer follows it.
        rows, listed = json.loads(files[C.MANIFEST]), lambda r: build({**files, C.MANIFEST: r if isinstance(r, bytes) else json.dumps(r).encode()})
        swap = lambda r, only=None: {**r, 'BurnMode': {1: 2, 2: 1}.get(r['BurnMode'], r['BurnMode'])} if only in (None, r['Name']) else r
        first = [{'Name': C.INSTALLER, 'Size': 1, 'Md5': '0' * 32, 'BurnMode': 3}]
        for changed in ([swap(r, C.INSTALLER) for r in rows], [swap(r) for r in rows], first + rows, rows + [{'Name': 'x', 'BurnMode': 3}], files[C.MANIFEST] + b' '):
            expect(1, "OtaFileInfo.json: not the ZIP's bytes", listed(changed))
            expect(1, 'all 4 listed files are there with the right size and MD5', listed(changed))
        expect(0, "manifest: the ZIP's, byte for byte", listed(rows))
        # After a transfer the glasses write only the rows they keep, without spaces. That one form counts too, and nothing near it.
        keep = [r for r in rows if r['BurnMode'] in (1, 2)]
        tight = lambda r: json.dumps(r, separators=(',', ':')).encode()
        assert len(keep) == 4 and len(rows) == 5 and len(tight(keep)) < len(files[C.MANIFEST])
        expect(0, "manifest: the ZIP's kept rows as the glasses write them, byte for byte", listed(tight(keep)))
        expect(1, 'nuttx_bth.bin: missing', build({**without('nuttx_bth.bin'), C.MANIFEST: tight(keep)}))
        expect(1, "nuttx_ap.bin: not the ZIP's bytes", build({**files, C.MANIFEST: tight(keep), 'nuttx_ap.bin': flip(files['nuttx_ap.bin'], 400000)}))
        near = [tight(keep[::-1]), tight([keep[1], keep[0]] + keep[2:]), tight([swap(keep[0])] + keep[1:]), tight([dict(reversed(r.items())) for r in keep]), tight(keep + keep[:1]),
                tight(rows), json.dumps(keep).encode(), tight(keep) + b'\n', tight([{**r, 'Md5': r['Md5'].upper()} for r in keep])]
        near += [tight(keep[:i] + keep[i + 1:]) for i in range(len(keep))]               # one row missing, each in turn
        for changed in near:
            expect(1, "OtaFileInfo.json: not the ZIP's bytes", listed(changed))
        for i in range(len(tight(keep))):                                                 # one changed byte, each in turn; some no longer parse
            expect(1, 'nuttx_ap.bin: equal', listed(flip(tight(keep), i)))
        # TMG27's backup refresh writes the kept rows indented by two spaces, with one newline at the end: the firmware build renders them
        # with json.dumps(rows, indent=2) + '\n' (firmware/build.py recovery_table) and the refresh fills in only the AP's MD5
        # (firmware/src/recovery-v1/backup_manifest.c). That one form counts too, and nothing near it.
        indented = lambda r: (json.dumps(r, indent=2) + '\n').encode()
        refresh = "manifest: the ZIP's kept rows as TMG27's backup refresh writes them, byte for byte"
        expect(0, refresh, listed(indented(keep)))
        expect(0, "manifest: the ZIP's, byte for byte", listed(rows))                     # the two older forms still count
        expect(0, "manifest: the ZIP's kept rows as the glasses write them, byte for byte", listed(tight(keep)))
        expect(1, 'nuttx_bth.bin: missing', build({**without('nuttx_bth.bin'), C.MANIFEST: indented(keep)}))
        for name in sorted(k for k in files if k != C.MANIFEST):                         # one changed byte in each member, in turn
            expect(1, "%s: not the ZIP's bytes" % name, build({**files, C.MANIFEST: indented(keep), name: flip(files[name], len(files[name]) // 2)}))
        extra = {'Name': 'extra.bin', 'Size': 1, 'Md5': hashlib.md5(b'x').hexdigest(), 'BurnMode': 1}
        near = [indented(keep + [extra]), indented(keep + keep[:1]), indented(rows), json.dumps(keep, indent=2).encode(), indented(keep) + b'\n',
                indented(keep).replace(b'\n', b'\r\n'), (json.dumps(keep, indent=4) + '\n').encode(), (json.dumps(keep, indent=2, sort_keys=True) + '\n').encode(),
                (json.dumps(keep, indent='\t') + '\n').encode(), indented(keep[::-1]), indented([{**r, 'Md5': r['Md5'].upper()} for r in keep])]
        near += [indented(keep[:i] + keep[i + 1:]) for i in range(len(keep))]           # one row missing, each in turn
        for changed in near:
            expect(1, "OtaFileInfo.json: not the ZIP's bytes", listed(changed))
        expect(1, 'not what the backup', build({**files, C.MANIFEST: indented(keep + [extra])}))   # an extra row whose file is absent
        expect(1, "OtaFileInfo.json: not the ZIP's bytes", build({**files, 'extra.bin': b'x', C.MANIFEST: indented(keep + [extra])}))   # and present
        for i in range(len(indented(keep))):                                              # one changed byte, each in turn
            expect(1, 'nuttx_ap.bin: equal', listed(flip(indented(keep), i)))
        # The form against what TMG27's refresh really wrote: TMG27's own ZIP list (tmg27-OtaFileInfo.json, the 3548 bytes of the release
        # candidate 2ab6d60e) gives the 1188 bytes 6526bf0a that the refresh left in the backup of the emulator runs 21-brfjr-02 a and c.
        real = (Path(__file__).resolve().parent / 'tmg27-OtaFileInfo.json').read_bytes()
        assert C.sha(real) == 'baf9674a4d02de9ec5b51a978c595c3831d7f412b0467eab8c16ba3ea853a196' and len(real) == 3548
        made = [f for f, said in C.lists_of(real).items() if 'refresh' in said]
        assert len(made) == 1 and len(made[0]) == 1188 and C.sha(made[0]) == '6526bf0a834309902d968d22f161c40b1512749511029da68e0724a754e9c4d2', made
        assert real == (json.dumps(json.loads(real), indent=2) + '\n').encode()           # the ZIP's own list has the same layout (build.py)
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
        # A ZIP that cannot be used says nothing about the backup: no result and its own exit code, whatever the order and the copy.
        raw = (t / 'fw.zip').read_bytes()
        (t / 'short.zip').write_bytes(raw[:-100])
        at = raw.index(good['nuttx_ap.bin'][:64]) + 5000
        (t / 'flipped.zip').write_bytes(flip(raw, at))                                    # the ZIP's own CRC notices
        (t / 'text.zip').write_text('not a ZIP')

        def packed(name, **changes):
            with zipfile.ZipFile(t / name, 'w') as z:
                for k, v in {**good, **changes}.items():
                    if v is not None:
                        z.writestr(k, v)
        packed('lacks.zip', **{'smf.json': None})
        packed('mixed.zip', **{'smf.json': b'?' * 33})                                    # a whole ZIP around a wrong member
        packed('nolist.zip', **{C.MANIFEST: None})
        packed('badlist.zip', **{C.MANIFEST: b'{'})
        packed('noinstaller.zip', **{C.MANIFEST: no_installer})
        for name, text in (('absent.zip', 'cannot be read'), ('short.zip', 'cannot be read'), ('flipped.zip', 'cannot be read'), ('text.zip', 'cannot be read'),
                           ('lacks.zip', 'own OtaFileInfo.json says: smf.json'), ('mixed.zip', 'own OtaFileInfo.json says: smf.json'), ('nolist.zip', 'has no OtaFileInfo.json'),
                           ('badlist.zip', 'does not parse'), ('noinstaller.zip', 'does not list nuttx_ota.bin')):
            for zips in ((name,), ('fw.zip', name), (name, 'fw.zip')):
                for copy in ('1', 'two', 'nothing'):                                      # whole, another package's, no copy at all
                    out = io.StringIO()
                    with contextlib.redirect_stdout(out):
                        got = C.main([str(t / copy)] + [x for z in zips for x in ('--zip', str(t / z))])
                    said = out.getvalue()
                    assert got == 5 and 'the ZIP %s ' % name in said and text in said and 'RESULT: none' in said and not any('RESULT: ' + r in said for r in C.NAMES), (zips, got, said)
        # Which ZIP to give: the docstring and --help say what the app's Flash copy page and README.md say.
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            assert C.main(['--help']) == 4
        for text in (C.__doc__, out.getvalue()):
            text = ' '.join(text.split())
            for words in ('"Backup complete"', 'the firmware that runs on the glasses', "RayNeo's own 1.0.7.22 does not renew the backup", 'more than once'):
                assert words in text, (words, text)
        for arguments in (['--help'], [], [str(t / '1')], [str(t / '1'), '--zap']):
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                assert C.main(arguments) == 4, arguments
        expect(2, 'never written', b'\xff' * len(whole))
        expect(2, 'none of the members', build({}))
        expect(2, 'none of the members', build({'note.txt': b'hello'}))
        # What the dump does not show is a read error, never "absent" or "incomplete".
        ap = whole.index(files['nuttx_ap.bin'][:4096]) // PAGE
        expect(3, 'unreadable pages', whole, lost=[ap])
        expect(3, "file system's own records", whole, lost=[0])
        expect(3, 'could not be read', b'\xff' * len(whole), lost=[5])
        expect(0, 'nuttx_ap.bin: equal', whole, lost=[len(whole) // PAGE - 1])             # an unreadable page in free space
        # An unreadable page in a metadata log hides the newer commits: the older state must not be reported as the present one.
        data, tags = contents(files)
        gone = [(DELETE, i, b'') for i in range(len(files), 0, -1)]
        own = "file system's own records"
        deleted = relog(data, log([tags, gone]))                                          # an update began: page 1 removes the backup
        expect(2, 'none of the members', deleted)
        expect(3, own, lose(deleted, 1), lost=[1])
        written = relog(data, log([tags[:3], tags[3:]]))                                  # page 1 brings the backup
        expect(0, 'nuttx_ap.bin: equal', written)
        expect(3, own, lose(written, 1), lost=[1])
        for newer in (0, 1):                                                              # the same with the newer state in the pair's other block
            for now, before, result, text in ((tags[:3], tags, 2, 'none of the members'), (tags, tags[:3], 0, 'nuttx_ap.bin: equal')):
                logs = log([before], 1), log([now], 2)
                both = relog(data, logs[1 - newer], logs[newer])
                expect(result, text, both)
                expect(3, own, lose(both, newer * BLOCK // PAGE), lost=[newer * BLOCK // PAGE])
                # The newer block's only commit is longer than a page and loses a later one: that block has no whole commit.
                count = len([t for t in now if t[0] == 0x401])
                long = [t for i in range(count, count + 4) for t in ((0x401, i, b''), (0x001, i, b'long%d' % i), (0x201, i, b'x' * 900))]
                logs = log([before], 1), log([now + long], 2)
                both, page = relog(data, logs[1 - newer], logs[newer]), newer * BLOCK // PAGE + 1
                expect(result, text, both)
                expect(3, own, lose(both, page), lost=[page])
        expect(3, own, whole, lost=[BLOCK // PAGE - 1])                                   # strict: the unused rest of such a block counts too
        # Every back pointer of a file's blocks counts. The bytes come out right by the first one alone, but littlefs takes the longest jump.
        long = {**good, 'nuttx_ap.bin': (hashlib.sha256(b'long').digest() * 40000)[:9 * BLOCK - 500]}
        entry = json.loads(long[C.MANIFEST])
        entry[0].update(Size=len(long['nuttx_ap.bin']), Md5=hashlib.md5(long['nuttx_ap.bin']).hexdigest())
        long[C.MANIFEST] = json.dumps(entry).encode()
        with zipfile.ZipFile(t / 'long.zip', 'w') as z:
            for k, v in long.items():
                z.writestr(k, v)
        big = build({k: v for k, v in long.items() if k != 'images.bin'})
        expect(0, 'nuttx_ap.bin: equal', big, zip='long.zip')
        top = struct.unpack('<II', Image(big).files['/nuttx_ap.bin'][1])[0]               # its last block, index 8; contents() lays them in order
        for index, count in ((2, 2), (4, 3), (6, 2), (8, 4)):
            for k in range(count):
                where = (top - 8 + index) * BLOCK + 4 * k
                assert struct.unpack('<I', big[where:where + 4])[0] == top - 8 + index - (1 << k)
                broken = big[:where] + struct.pack('<I', 140) + big[where + 4:]
                expect(1, 'nuttx_ap.bin: damaged', broken, zip='long.zip')
                if k:
                    expect(1, 'pointer %d of its block %d is wrong' % (k, index), broken, zip='long.zip')
        expect(3, 'nuttx_ap.bin: unreadable pages', lose(big, (top - 1) * BLOCK // PAGE), lost=[(top - 1) * BLOCK // PAGE], zip='long.zip')
        # An unreadable page with a file's block pointers: the zeros lead to block 0, and its revision count out of the partition.
        far = build(files, 1000)
        last = struct.unpack('<II', Image(far).files['/nuttx_ap.bin'][1])[0] * BLOCK // PAGE
        expect(0, 'nuttx_ap.bin: equal', far)
        expect(3, 'nuttx_ap.bin: unreadable pages', lose(far, last), lost=[last])
        # A part whose row does not count its unreadable pages: the older state would pass for the present one. No count is not "none".
        def uncounted(*keys, **kw):
            def change(m):
                for k in keys:
                    m['segments']['6:0'].pop(k)
                m['segments']['6:0'].update(kw)
            return change
        for image in (whole, lose(relog(data, log([tags, gone])), 1), build({}), build(without('nuttx_bth.bin'))):
            for change in (uncounted('lost', 'lostPages'), uncounted('lost'), uncounted('lostPages'), uncounted(lost=None), uncounted(lostPages=None), uncounted(lost='0'),
                           uncounted(lost=-1), uncounted(lost=False), uncounted(lostPages=['1']), uncounted(lostPages=[1]), uncounted(lost=1.0, lostPages=[1])):
                expect(3, 'how many pages could not be read in the part of region 6 at 0x0', image, edit=change)
        expect(0, 'nuttx_ap.bin: equal', whole, edit=lambda m: m['segments']['1:0'].pop('lost', None))   # other regions are not judged
        expect(3, 'no part at 0x200000', whole, drop=0x200000)
        expect(3, 'not the one the phone received', whole, change=0x200010)
        expect(3, 'cannot be read', flip(whole, 40))
        # Parts of two firmware states are never judged, and the output says which firmware and when.
        a, b = 'a' * 64, 'b' * 64
        stamp = lambda s: time.strftime('%Y-%m-%d %H:%M:%S %z', time.localtime(s))
        expect(0, 'firmware: TMG26, build ' + a, whole, builds=(a, a, a))
        expect(0, 'oldest %s, newest %s' % (stamp(1765800000), stamp(1765800000 + 60 * 10)), whole, builds=(a, a, a))
        for image in (whole, build({})):                                                  # COMPLETE and ABSENT without the rule
            expect(3, 'different firmware', image, builds=(a, a, b))
            expect(3, 'different firmware', image, builds=(a, b, a))
        # A copy that the phone calls out of date is not judged: no COMPLETE, INCOMPLETE or ABSENT, whatever the image holds.
        part, seg = build(without('nuttx_bth.bin')), lambda key, **kw: lambda m: m['segments'][key].update(kw)
        for image, result in ((whole, 0), (part, 1), (build({}), 2), (b'\xff' * len(whole), 2)):
            expect(result, 'firmware: TMG26', image)                                      # the same image in a good copy
            expect(3, 'changed after this copy began', image, flag=True)
            expect(3, 'saw other firmware on the glasses', image, edit=lambda m: m.update(otherFirmware=True))
            expect(3, 'the firmware of the copy', image, builds=None)                     # an older phone build's manifest
            expect(3, 'the firmware of the copy', image, edit=lambda m: m.pop('build'))
            expect(3, 'the firmware of 1 of 11 parts', image, builds=(a, None, a))        # the file list
            expect(3, 'the firmware of 1 of 11 parts', image, edit=lambda m: m['segments']['6:200000'].pop('build'))
            expect(3, 'the firmware of 1 of 11 parts', image, edit=lambda m: m['segments']['1:0'].pop('build'))
            expect(3, 'the firmware of the copy', image, edit=lambda m: m.update(build='unknown'))   # a filler is no firmware
            expect(3, 'the manifest cannot be read', image, edit=seg('6:0', build=[a]))   # a value the phone never writes
        # Why the last run stopped is one line of the output and changes no result, also when it is not what the phone writes.
        stop = lambda **kw: lambda m: m.update(lastStop={'problem': 'flashDump.problem.noTemperature', 'result': 18, 'part': '6.200000', 'at': 1765800000, **kw})
        said = 'last stop: %s, noTemperature' % stamp(1765800000)
        for image, result in ((whole, 0), (part, 1), (build({}), 2)):
            expect(result, said + ", the glasses' result 18, at part 6.200000\n", image, edit=stop())
            expect(result, said + '\n', image, edit=stop(result=None, part=None))
            expect(3, said, image, flag=True, edit=stop())
            for odd in (stop(problem='glasses-1'), stop(at='x'), stop(at=1e99), lambda m: m.update(lastStop=[1])):
                expect(result, 'last stop: not readable\n', image, edit=odd)
            expect(result, said + '\n', image, edit=stop(result='RN0011', part='RN0011'))
        # An error that nobody thought of is no answer: READ ERROR, not Python's exit code 1. The details go to stderr.
        for odd in (lambda m: m['segments']['6:0'].pop('offset'), lambda m: m['segments']['6:200000'].pop('length'), seg('6:0', offset=[0]), seg('1:0', at=1e30)):
            for image in (whole, part):
                err = io.StringIO()
                with contextlib.redirect_stderr(err):
                    expect(3, 'an unexpected error of this tool', image, edit=odd)
                assert 'Traceback' in err.getvalue()
        # Names and labels from the copy cannot add a line that looks like the result (expect() counts them), nor break a line.
        for end in ('\n', '\r', '\x0b', '\x85', '\u2028'):
            name = 'x%sRESULT: COMPLETE' % end
            expect(0, 'RESULT: COMPLETE (1)', build({**files, name: b'x'}))
            expect(1, 'not what the backup', listed(json.dumps(rows + [{'Name': name, 'Size': 1, 'Md5': '', 'BurnMode': 1}]).encode()))
            expect(0, 'firmware: ', whole, edit=lambda m: m.update(firmware=name))
        for name in ('RESULT: COMPLETE', 'RESULT'):                                       # a line that begins with a name
            expect(1, '\n  %s: not what the backup' % name, listed(json.dumps(rows + [{'Name': name, 'Size': 1, 'Md5': '', 'BurnMode': 1}]).encode()))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            C.main([str(t / '1'), '--zip', str(t / 'fw.zip')])
        assert 'last stop' not in out.getvalue()                                          # a manifest without it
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
    import tests_resource                                         # the other tool here; its tests use this file's images
    tests_resource.main()
