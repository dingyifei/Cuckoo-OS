#!/usr/bin/env python3
"""Test-only pins with stock 1.0.7.22 as the only package, for glasses on 1.0.6.11, on the full 1.0.37 host.

stock1722_pins.py ZIP OUT

Writes, from the pinned stock ZIP and nothing else:
  OUT/FirmwarePins.h        made by the real generator (phone_pins.py release_pins and render), so the tests compile what a release
                            would. Compile with -include: its include guard then keeps the tree's own FirmwarePins.h out;
  OUT/flash-sequence.json   tests/flash-sequence-1021.json with this ZIP's size, versions, manifest and files. The frame order and
                            shapes stay the recording, made with RayNeo AI 1.0.21: nothing here says what 1.0.37 sends.
No release looks like this: releases.json refuses a stock package alone (phone_pins.py RELEASE_LINES). test.py uses the pins for the
wizard and the recorded sequence, where RayNeo's own firmware must go through the gate whatever stands beside it.
"""
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import zipfile

BASE, LABEL, ACCEPT = '1.0.7.22', 'STOCK-1.0.7.22', ['1.0.6.11']
BYTES, SHA256 = 10720077, '2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'
HERE = Path(__file__).resolve().parent
TOOL = HERE.parents[1]/'firmware/tools/phone_pins.py'


def main(archive, out):
    archive, out = Path(archive), Path(out)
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
    pp.stock_zip = lambda base, inputs=None: archive
    release = {'firmware': LABEL, 'stockBase': BASE, 'hosts': ['1037-full'], 'acceptCurrent': ACCEPT,
               'zip': {'input': archive.name, 'bytes': BYTES, 'sha256': SHA256}}
    computed = pp.release_pins('c0', release, archive, build)
    out.mkdir(parents=True, exist_ok=True)
    (out/'FirmwarePins.h').write_bytes(pp.render({'c0': release}, {'c0': [computed]})['FirmwarePins.h'])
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
    print('stock %s: %d files, %d slices, %d bytes' % (BASE, len(plan), recorded['totalSlices'], recorded['totalSliceBytes']))


if __name__ == '__main__':
    main(*sys.argv[1:])
