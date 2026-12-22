"""The recovery table in a built 1.0.7.22 package, and its C renderer, against the packed files themselves: the table is
in the AP image exactly once, names every companion file by length and SHA-256, and renders the filtered manifest byte
for byte; build.py refuses a damaged or unrelated table.

  python3 -I firmware/tests/backup_manifest_test.py --zip <firmware ZIP>
"""
import argparse
import ctypes
import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import tempfile

FW = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('port_build', FW / 'build.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--zip', required=True, type=Path)
    args = parser.parse_args()
    digest = hashlib.sha256(args.zip.read_bytes()).hexdigest()
    files, rows = build.safe_zip(args.zip, digest, '1.0.7.22')
    ap = files['nuttx_ap.bin']
    # Filter the serialized package by dropping complete mode-3 objects. Do
    # not use the table generator's serializer as the oracle for this test.
    original = files['OtaFileInfo.json']
    assert original.startswith(b'[\n  {') and original.endswith(b'\n  }\n]\n')
    items = original[2:-3].split(b'\n  },\n  {')
    assert len(items) == len(rows)
    keep = [k for k, row in enumerate(rows) if row['BurnMode'] in (1, 2)]
    assert len(keep) == 7 and keep[0] == 0
    expected = b'[\n' + b'\n  },\n  {'.join(items[i] for i in keep)
    expected += b'\n  }\n]\n' if keep[-1] != len(items)-1 else b'\n]\n'
    assert json.loads(expected) == [rows[i] for i in keep]
    assert hasattr(build, 'recovery_table'), 'no build-time recovery table'
    table = build.recovery_table(files, rows, len(ap))
    assert len(table) == 224 + 8192
    assert struct.unpack_from('<I', table)[0] == len(ap)
    assert hashlib.md5(ap).hexdigest().encode() not in table
    assert hashlib.sha256(ap).digest() not in table
    for k, row in enumerate(r for r in json.loads(expected) if r['Name'] != 'nuttx_ap.bin'):
        data = files[row['Name']]
        assert struct.unpack_from('<I32s', table, 4+36*k) == (len(data), hashlib.sha256(data).digest())
    # Different AP contents of the same length must not change their own table.
    assert build.recovery_table({**files, 'nuttx_ap.bin': bytes(len(ap))}, rows, len(ap)) == table
    changed = {**files, 'nuttx_bth.bin': files['nuttx_bth.bin'] + b'X'}
    assert build.recovery_table(changed, rows, len(ap)) != table
    for bad in (table[:-1], table[:224] + bytes(8192), build.recovery_table(changed, rows, len(ap))):
        try:
            build.check_recovery_table(files, rows, bad)
        except ValueError:
            pass
        else:
            raise AssertionError('build accepted damaged or unrelated recovery data')
    build.check_recovery_table(files, rows, table)
    assert ap.count(table) == 1, 'expected exactly one table in packaged AP'
    with tempfile.TemporaryDirectory() as t:
        lib = Path(t) / 'render.dylib'
        src = FW / 'src/recovery-v1'
        subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-shared',
                        '-fPIC', str(src / 'backup_manifest.c'), '-o', str(lib)], check=True)
        render = ctypes.CDLL(str(lib)).br_render_manifest
        render.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_void_p, ctypes.c_void_p]
        render.restype = ctypes.c_uint
        out = ctypes.create_string_buffer(8192)
        assert ap[:4] == b'\xff' * 4
        live = struct.pack('<I', 0xbe57ec1c) + ap[4:]
        md5 = hashlib.md5(b'\xff' * 4 + live[4:]).digest()
        n = render(table, len(table), md5, out)
        assert n == len(expected) and out.raw[:n] == expected
        assert not render(table, len(table)-1, md5, out)
        broken = table[:222] + b'\xff\xff' + table[224:]
        assert not render(broken, len(broken), md5, out)
    print('PASS', digest, 'AP', len(ap), 'table', len(table), 'manifest', len(expected),
          'six companion hashes, normalized AP, canonical filtered bytes, once in the AP image')


if __name__ == '__main__':
    main()
