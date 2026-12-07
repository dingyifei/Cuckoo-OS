"""Write a build-inputs.json `newOnly` block (build.py check_new_only) from a short row list, taking every pinned byte from
the stock AP images. Offline and read-only on its inputs; never connects to a device.

  python3 -I firmware/tools/new_only_block.py --rows ROWS.json --stock-new ZIP --stock-old ZIP --out BLOCK.json

ROWS.json: {"note": str, "linkld": [{"symbol", "address", "what", "counterpart"}], "edits": [{"role", "address",
"callee", "counterpart"}]}, where a counterpart is {"none": reason} or {"old": address, "refusedBy": rule}. For each
code row the tool pins the shortest even length from build.NEW_ONLY_PIN up to 64 bytes that is whole instructions from
an instruction start (build.whole_window) and unique in the new AP (BL/B.W displacements masked); for each edit, the 4-byte BL there and the same kind of window on each side; for each
counterpart with an old address, oldBytes = [build.NEW_ONLY_PIN, sha256 of that many old AP bytes at it]. It refuses a
row whose bytes no window up to 64 bytes makes unique, a stock ZIP whose AP is not the pinned one, and a callee that the
BL does not reach (callee addresses: the row list, or the tree's link.ld). build.py checks the result again."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import zipfile

FW = Path(__file__).resolve().parents[1]
MAX_PIN = 64


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def unique_window(build, ap, start, forward):
    """The shortest even window from build.NEW_ONLY_PIN to MAX_PIN bytes that starts at `start` (forward) or ends there
    (backward), is whole instructions from an instruction start (build.whole_window) and is unique in `ap` at its
    place; raises when none is."""
    for n in range(build.NEW_ONLY_PIN, MAX_PIN + 1, 2):
        lo = start if forward else start - n
        data = ap[lo:lo + n]
        if build.whole_window(ap, lo, n) is None and build.masked_hits(ap, data) == [lo]:
            return data
    raise SystemExit('no window of %d..%d bytes %s file offset %#x is unique in the stock AP' % (
        build.NEW_ONLY_PIN, MAX_PIN, 'from' if forward else 'before', start))


def counterpart(build, old_ap, c):
    if 'none' in c:
        return {'none': c['none']}
    at = (int(c['old'], 16) & ~1) - build.FLASH
    n = build.NEW_ONLY_PIN
    return {'old': c['old'], 'oldBytes': [n, hashlib.sha256(old_ap[at:at + n]).hexdigest()], 'refusedBy': c['refusedBy']}


def block(rows, new_zip, old_zip, linked=None):
    build = load(FW/'build.py', 'new_only_block_build')
    base = '1.0.6.11'
    ap = zipfile.ZipFile(new_zip).read('nuttx_ap.bin')
    old_ap = zipfile.ZipFile(old_zip).read('nuttx_ap.bin')
    pin = build.load_tool('stock_zip').pinned(base)['members']['nuttx_ap.bin']
    assert build.sha(ap) == pin, 'the new stock AP is not the pinned %s one' % base
    linked = dict(linked or {})
    out = {'base': base, 'stockAP': pin, 'note': rows['note'], 'linkld': [], 'edits': []}
    for r in rows['linkld']:
        address = int(r['address'], 16)
        assert address & 1, r['symbol'] + ': a code address needs its Thumb bit'
        data = unique_window(build, ap, (address & ~1) - build.FLASH, True)
        out['linkld'].append({'symbol': r['symbol'], 'address': r['address'], 'bytes': data.hex(), 'what': r['what'],
                              'counterpart': counterpart(build, old_ap, r['counterpart'])})
        linked[r['symbol']] = address
    for r in rows['edits']:
        address = int(r['address'], 16)
        at = address - build.FLASH
        before = ap[at:at + 4]
        callee = linked.get(r['callee'])
        assert callee is not None and build.bl_target(address, before) == callee & ~1, '%s: the BL at %s does not reach %s' % (
            r['role'], r['address'], r['callee'])
        out['edits'].append({'role': r['role'], 'offset': hex(at), 'address': r['address'], 'before': before.hex(), 'pad': 0,
                             'callee': r['callee'],
                             'context': [unique_window(build, ap, at, False).hex(), unique_window(build, ap, at + 4, True).hex()],
                             'counterpart': counterpart(build, old_ap, r['counterpart'])})
    return out


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument('--rows', type=Path, required=True)
    parser.add_argument('--stock-new', type=Path, required=True)
    parser.add_argument('--stock-old', type=Path, required=True)
    parser.add_argument('--link-ld', type=Path, help='link.ld for callees not in the row list (default: the tree\'s)')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args(argv)
    build = load(FW/'build.py', 'new_only_block_build_links')
    linked = build.link_symbols(args.link_ld.parent if args.link_ld else None)
    result = block(json.loads(args.rows.read_text()), args.stock_new, args.stock_old, linked)
    args.out.write_text(json.dumps(result, indent=1) + '\n')
    print('newOnly block: %d link.ld rows, %d edits -> %s' % (len(result['linkld']), len(result['edits']), args.out))
    return 0


if __name__ == '__main__':
    sys.exit(main())
