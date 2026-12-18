"""Write a build-inputs.json `newOnly` block (build.py check_new_only) from a short row list, taking every pinned byte from
the stock AP images. Offline and read-only on its inputs; never connects to a device.

  python3 -I firmware/tools/new_only_block.py --rows ROWS.json --stock-new ZIP --stock-old ZIP --out BLOCK.json

ROWS.json: {"note": str, "linkld": [{"symbol", "address", "what", "counterpart"}], "edits": [{"role", "address",
"callee", "counterpart"} | {"role", "address", "entry", "counterpart"}]}, where a counterpart is {"none": reason} or
{"old": address, "refusedBy": rule[, "routes": [route, ...]]}. An edit with "callee" is a call site (kind bl); one with
"entry" ("call" or "pointer") is an entry trampoline (kind bw, an "Entry trampoline <n>" role), and the row list must
then hold its resume_<n> link.ld row at its address + 5. For each code row the tool pins the shortest even length from
build.NEW_ONLY_PIN up to 64 bytes that is whole instructions from an instruction start (build.whole_window) and unique
in the new AP (BL/B.W displacements masked); for each call site, the 4-byte BL there and the same kind of window on
each side; for each entry trampoline, its 4 bytes (position independent, build.displaced_pi) and the same kind of pin
from its address, after checking its entry proof (build.entry_proof); for each counterpart with an old address, oldBytes
= [build.NEW_ONLY_PIN, sha256 of that many old AP bytes at it], with its routes as given. It refuses a row whose bytes
no window up to 64 bytes makes unique, a stock ZIP whose AP is not the pinned one, a callee that the BL does not reach
(callee addresses: the row list, or the tree's link.ld), an entry trampoline without its resume row, entry proof or
position-independent bytes, and a counterpart that build.check_counterpart refuses (routes, resume rows). build.py
checks the result again."""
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
    out = {'old': c['old'], 'oldBytes': [n, hashlib.sha256(old_ap[at:at + n]).hexdigest()], 'refusedBy': c['refusedBy']}
    if 'routes' in c:
        out['routes'] = list(c['routes'])
    return out


def block(rows, new_zip, old_zip, linked=None):
    build = load(FW/'build.py', 'new_only_block_build')
    ap = zipfile.ZipFile(new_zip).read('nuttx_ap.bin')
    old_ap = zipfile.ZipFile(old_zip).read('nuttx_ap.bin')
    # the base is the one pinned stock base whose AP this is (stock_zip.py PINS or OFFICIAL): 1.0.6.11 today, 1.0.7.22
    # for the block written after the switch (S4)
    stock_zip = build.load_tool('stock_zip')
    bases = [b for b, p in {**stock_zip.PINS, **stock_zip.OFFICIAL}.items() if p['members']['nuttx_ap.bin'] == build.sha(ap)]
    assert len(bases) == 1, 'the new stock AP is not the AP of one pinned stock base (tools/stock_zip.py PINS, OFFICIAL)'
    base = bases[0]
    pin = stock_zip.pinned(base)['members']['nuttx_ap.bin']
    linked = dict(linked or {})
    out = {'base': base, 'stockAP': pin, 'note': rows['note'], 'linkld': [], 'edits': []}
    for r in rows['linkld']:
        address = int(r['address'], 16)
        assert address & 1, r['symbol'] + ': a code address needs its Thumb bit'
        data = unique_window(build, ap, (address & ~1) - build.FLASH, True)
        out['linkld'].append({'symbol': r['symbol'], 'address': r['address'], 'bytes': data.hex(), 'what': r['what'],
                              'counterpart': counterpart(build, old_ap, r['counterpart'])})
        linked[r['symbol']] = address
    listed = {r['symbol']: int(r['address'], 16) for r in rows['linkld']}
    for r in rows['edits']:
        address = int(r['address'], 16)
        at = address - build.FLASH
        before = ap[at:at + 4]
        if 'entry' in r:
            role = r['role']
            assert role.startswith('Entry trampoline ') and not address & 1, '%s: an entry row is an Entry trampoline at an even address' % role
            why = build.displaced_pi(before)
            assert why is None, '%s: the 4 bytes at %s are not position independent: %s' % (role, r['address'], why)
            assert build.entry_proof(ap, address, r['entry']), '%s: no %r entry proof at %s' % (role, r['entry'], r['address'])
            resume = 'resume_' + role.removeprefix('Entry trampoline ')
            assert listed.get(resume) == address + 5, '%s: the row list needs %s at %s' % (role, resume, hex(address + 5))
            out['edits'].append({'role': role, 'offset': hex(at), 'address': r['address'], 'before': before.hex(), 'pad': 0,
                                 'entry': r['entry'], 'bytes': unique_window(build, ap, at, True).hex(),
                                 'counterpart': counterpart(build, old_ap, r['counterpart'])})
            continue
        callee = linked.get(r['callee'])
        assert callee is not None and build.bl_target(address, before) == callee & ~1, '%s: the BL at %s does not reach %s' % (
            r['role'], r['address'], r['callee'])
        out['edits'].append({'role': r['role'], 'offset': hex(at), 'address': r['address'], 'before': before.hex(), 'pad': 0,
                             'callee': r['callee'],
                             'context': [unique_window(build, ap, at, False).hex(), unique_window(build, ap, at + 4, True).hex()],
                             'counterpart': counterpart(build, old_ap, r['counterpart'])})
    # the counterpart rules (routes unless the base is exempt; a resume row carried with its edit), as build.py checks them
    entries = {'resume_' + e['role'].removeprefix('Entry trampoline '): e['counterpart'] for e in out['edits'] if 'entry' in e}
    need = base not in build.NEW_ONLY_ROUTES_EXEMPT
    for row in out['linkld']:
        build.check_counterpart(row['symbol'], row['counterpart'], need, entries.get(row['symbol']))
    for row in out['edits']:
        build.check_counterpart(row['role'], row['counterpart'], need)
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
    print('newOnly block: %d link.ld rows, %d edits (%d entry trampolines) -> %s' % (
        len(result['linkld']), len(result['edits']), sum('entry' in e for e in result['edits']), args.out))
    return 0


if __name__ == '__main__':
    sys.exit(main())
