#!/usr/bin/env python3
"""Test-only pins for a release of stock 1.0.7.22 alone, the firmware the 1.0.37 host is for (C40).

stock1722_pins.py ZIP OUT [HOST ...]   (HOST: 1037-full, 1021-full; default 1037-full)

Writes, from the pinned stock ZIP and nothing else:
  OUT/FirmwarePins.h        made by the real generator (phone_pins.py release_pins and render), so the tests compile what a release
                            would. Compile with -include: its include guard then keeps the tree's own FirmwarePins.h out;
  OUT/flash-sequence.json   tests/flash-sequence-1021.json with this ZIP's size, versions, manifest and files. The frame order and
                            shapes stay the 1.0.21 recording: nothing here says what RayNeo AI 1.0.37 sends.
releases.json lists such a release since C40; test.py checks that these pins are its pins. They stay for the runs that test another
release and for a release with both hosts, which phone_pins.py refuses.
"""
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import zipfile

BASE, LABEL, ACCEPT = '1.0.7.22', 'STOCK-1.0.7.22', ['1.0.6.11', '1.0.7.22']
BYTES, SHA256 = 10720077, '2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'
HERE = Path(__file__).resolve().parent
TOOL = HERE.parents[1]/'firmware/tools/phone_pins.py'


def main(archive, out, *hosts):
    archive, out, hosts = Path(archive), Path(out), list(hosts) or ['1037-full']
    raw = archive.read_bytes()
    if len(raw) != BYTES or hashlib.sha256(raw).hexdigest() != SHA256:
        raise SystemExit('not the pinned stock 1.0.7.22 ZIP: ' + archive.name)
    spec = importlib.util.spec_from_file_location('stock1722_phone_pins', TOOL)
    pp = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pp)
    build = pp.load_build()
    with zipfile.ZipFile(archive) as z:
        files = {name: z.read(name) for name in z.namelist()}
    manifest = files['OtaFileInfo.json']
    rows = json.loads(manifest)
    # build.py doesn't know this base in this tree: tell this process's copy of it, from the pinned ZIP.
    if BASE not in build.STOCK_BASES:
        build.STOCK_BASES += (BASE,)
        build.STOCK_SHAPES[BASE] = {'payloads': tuple(sorted(r['Name'] for r in rows)), 'container': 'official', 'phoneRelease': True}
    pp.load_build = lambda root=None: build
    pp.stock_zip = lambda base, inputs=None: archive
    release = {'firmware': LABEL, 'stockBase': BASE, 'hosts': hosts, 'acceptCurrent': ACCEPT,
               'zip': {'input': archive.name, 'bytes': BYTES, 'sha256': SHA256}}
    computed = pp.release_pins('c40', release, archive, build)
    out.mkdir(parents=True, exist_ok=True)
    (out/'FirmwarePins.h').write_bytes(pp.render({'c40': release}, {'c40': [computed]})['FirmwarePins.h'])
    size = 51200
    recorded = json.loads((HERE/'flash-sequence-1021.json').read_text())
    steps, sent = [], False
    for step in recorded['steps']:
        kind, body = step['type'], step.get('json')
        if kind == 7:
            if not sent:   # every file of the manifest, in its order, in place of the recorded plan
                for row in rows:
                    n = len(files[row['Name']])
                    slices = (n + size - 1)//size
                    steps.append({'d': 'tx', 'type': 7, 'name': row['Name'], 'bytes': n, 'slices': slices,
                                  'first': min(size, n), 'last': n - (slices - 1)*size})
            sent = True
            continue
        step = json.loads(json.dumps(step))
        if kind == 3 and step['d'] == 'tx':
            step['json']['OtaSize'] = BYTES
        elif kind == 6 and step['d'] == 'tx':
            step.update(jsonBytes=len(manifest), jsonSha256=hashlib.sha256(manifest).hexdigest())
        elif isinstance(body, dict):
            if 'OsVersion' in body:
                step['json']['OsVersion'] = 'Strix OS ' + (BASE if sent else ACCEPT[0])
            if 'OtaVersion' in body:
                step['json']['OtaVersion'] = 'Strix OS ' + BASE
        steps.append(step)
    plan = [s for s in steps if s['type'] == 7]
    recorded.update(note='stock1722_pins.py: the recorded frame order with the files of stock ' + BASE, steps=steps,
                    totalSlices=sum(s['slices'] for s in plan), totalSliceBytes=sum(s['bytes'] for s in plan))
    (out/'flash-sequence.json').write_text(json.dumps(recorded, indent=1) + '\n')
    print('stock %s for %s: %d files, %d slices, %d bytes' % (BASE, ' '.join(hosts), len(plan), recorded['totalSlices'], recorded['totalSliceBytes']))


if __name__ == '__main__':
    main(*sys.argv[1:])
