"""The recorder list guard as built, read from the AP image of a firmware ZIP and the plain build that made it (--built,
the gate's fw-build or a queue job's; this test never builds). Every stock address comes from build-inputs.json ('Call
site rec_load' and its newOnly row) and link.ld; none is written here.

Checks:
  1. stock: the site holds its before bytes, a BL to stock_rec_load; the newOnly pins of stock_rec_load,
     stock_rec_store_new and stock_rename hold in stock and are unchanged in the built image;
  2. built: the site is a BL to rec_hook_load, and its pinned context on both sides is stock's;
  3. rec_hook_load is mov r0,r4 (init's service) and a B.W to rec_load;
  4. rec_load branches only to stock_rec_load (twice), stock_rename (once), stock_rec_store_new (once), tap_fs_errno and
     native_log;
  5. nothing else reaches rec_hook_load or rec_load: no other 32- or 16-bit branch (every stock halfword, the module's
     instruction starts by its mapping symbols) and no stored pointer.

  python3 -I firmware/tests/rec_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP> --built <build dir>
"""
from pathlib import Path
import argparse, importlib.util, json, struct

FW = Path(__file__).resolve().parents[1]
spec_ = importlib.util.spec_from_file_location('rec_image_hook', FW/'tests'/'battery_hook_image_test.py')
hook = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(hook)
FLASH = hook.FLASH
ROLE = 'Call site rec_load'
CALLEES = {'stock_rec_load': 2, 'stock_rename': 1, 'stock_rec_store_new': 1, 'tap_fs_errno': 1, 'native_log': 1}


def link():
    spec = importlib.util.spec_from_file_location('rec_image_build', FW/'build.py')
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    return {k: v & ~1 for k, v in build.link_symbols().items()}


def check(zip_path, stock_zip, built):
    spec = json.loads((FW/'build-inputs.json').read_text())
    edit = next(e for e in spec['edits'] if e['role'] == ROLE)
    row = next(e for e in spec['newOnly']['edits'] if e['role'] == ROLE)
    pins = {r['symbol']: r for r in spec['newOnly']['linkld'] if r['symbol'] in CALLEES}
    assert edit['kind'] == 'bl' and edit['target'] == 'rec_hook_load' and set(pins) == {'stock_rec_load', 'stock_rename', 'stock_rec_store_new'}
    image, stock = hook.ap(zip_path), hook.ap(stock_zip)
    symbols, runs = hook.built_symbols(zip_path, built)
    linked = link()
    site = int(edit['address'], 16)
    # 1. stock
    assert stock[site - FLASH:site - FLASH + 4].hex() == edit['before'] and hook.branch32(stock, site) == ('bl', linked['stock_rec_load']), 'stock: the site is not the BL to the list load'
    for name, r in pins.items():
        at, want = int(r['address'], 16) - 1 - FLASH, bytes.fromhex(r['bytes'])
        assert linked[name] == at + FLASH and stock[at:at + len(want)] == want == image[at:at + len(want)], '%s: its pinned bytes changed' % name
    # 2. the site as built, its context stock's
    stub, body = symbols['rec_hook_load'], symbols['rec_load']
    assert hook.expect_branch(image, site, 'bl', 'the site') == stub, 'the site does not call rec_hook_load'
    ahead, after = (bytes.fromhex(x) for x in row['context'])
    o = site - FLASH
    assert image[o - len(ahead):o] == stock[o - len(ahead):o] == ahead and image[o + 4:o + 4 + len(after)] == after, 'the site context changed'
    # 3. the shim
    assert hook.half(image, stub) == 0x4620, 'rec_hook_load does not start with mov r0,r4'
    assert hook.expect_branch(image, stub + 2, 'b.w', 'the shim') == body, 'rec_hook_load does not branch to rec_load'
    # code starts of the module (mapping symbols), as the battery test decodes them
    module = (FLASH + len(stock) - 8, FLASH + len(image) - 8)
    _text, _rodata, code_runs = runs
    starts, data = set(), []
    for lo, hi, kind in code_runs:
        if kind == 'd':
            data.append((lo, hi)); continue
        a = lo
        while a < hi:
            starts.add(a); a += 4 if hook.half(image, a) >> 11 in (0b11101, 0b11110, 0b11111) else 2
    # 4. rec_load's calls
    end = min([v for v in symbols.values() if v > body] + [module[1]])
    calls = {}
    for a in sorted(x for x in starts if body <= x < end):
        got = hook.branch32(image, a)
        if got and got[0] in ('bl', 'b.w'):
            names = [n for n in CALLEES if linked.get(n, symbols.get(n)) == got[1]]
            assert names, 'rec_load branches to %#x, which is none of %s' % (got[1], sorted(CALLEES))
            calls[names[0]] = calls.get(names[0], 0) + 1
    assert calls == CALLEES, 'rec_load calls %s, expected %s' % (calls, CALLEES)
    # 5. no other way in
    decodes = lambda a: not module[0] <= a < module[1] or a in starts or any(lo <= a < hi for lo, hi in data)
    found = set()
    for off in range(0, len(image) - 8 - 3, 2):
        a = FLASH + off
        for got in ((hook.branch32(image, a), hook.branch16(image, a)) if decodes(a) else ()):
            if got and got[1] in (stub, body):
                found.add((a, got[1]))
        if off % 4 == 0 and struct.unpack_from('<I', image, off)[0] & ~1 in (stub, body):
            found.add((a, 'pointer'))
    assert found == {(site, stub), (stub + 2, body)}, 'other ways in: %s' % sorted((hex(a), str(t)) for a, t in found)
    return site, stub, body


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--zip', type=Path, required=True)
    parser.add_argument('--stock', type=Path, required=True)
    parser.add_argument('--built', type=Path, required=True, help='the plain build that made the ZIP (StrixOS-*.zip, symbols.json, module.elf)')
    args = parser.parse_args()
    site, stub, body = check(args.zip.resolve(), args.stock.resolve(), args.built.resolve())
    print('PASS rec image: init BL %#x -> rec_hook_load %#x (mov r0,r4; B.W rec_load %#x); rec_load calls the list load twice, rename, '
          'the store maker, errno and the log, nothing else; no other branch or stored pointer into either' % (site, stub, body))


if __name__ == '__main__':
    main()
