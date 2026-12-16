"""TMG25 Do Not Disturb overlay: its three call sites as built, read from the AP image of a firmware ZIP.

Symbols come from a build of the tree that must be the given ZIP byte for byte (tests/battery_hook_image_test.py's
build_symbols / built_symbols, whose helpers this test reuses): --built DIR takes a plain build already made (the gate's
fw-build), --llvm-bin DIR builds on the host with that toolchain, and by default the tree is built once in the toolchain
container. Every stock address comes from build-inputs.json (the edits and their newOnly rows), the active rebase table
and link.ld; none is written here.

Checks:
  1. the three sites ('Call site dnd_lottie', 'Call site dnd_refresh_ensure', 'Call site dnd_refresh_lang'): in the stock
     image each holds its build-inputs.json before bytes, a BL to its callee's link.ld address (stock_pack_load,
     stock_dnd_refresh, stock_dnd_refresh), and is a newOnly row naming that callee or a row of the active rebase table at
     the same address and before; in the built image a
     BL to its target (dnd_lottie_load, dnd_refresh, dnd_refresh) and nothing else changed in the three enclosing stock
     functions (each pinned by the SHA-256 of its stock bytes, the four site bytes the only difference);
  2. the two callees (stock_dnd_refresh, stock_pack_load) are byte-identical in the built image to stock and pinned by the
     SHA-256 of their stock bytes (the extents the private index gives: the function up to its literal pool);
  3. dnd_refresh's first call (BL or B.W, in instruction order from its entry) is stock_dnd_refresh; dnd_lottie_load calls
     or tail-calls stock_pack_load; neither calls anything outside stock_dnd_refresh, stock_pack_load, tft_page_font,
     menu_text_font, native_align, tio_lv_label_get_text, tft_text_covered, tb_guard_on, i18n_manager and
     i18n_current_code (the last two for the covered-language rule), directly or through a linker long-branch thunk,
     or the module helper dnd_language_covered, which calls nothing but i18n_manager and i18n_current_code;
  4. nothing else in the image reaches dnd_refresh or dnd_lottie_load: the battery test's scan (BL, BLX, B.W, B<c>.W, B,
     B<c>, CBZ, CBNZ at every halfword of the stock part, at each instruction start of the module's code runs, and every
     aligned word as a stored pointer) finds exactly the three sites.

  python3 -I firmware/tests/dnd_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse
import hashlib
import importlib.util
import json
import struct
import sys

FW = Path(__file__).resolve().parents[1]
spec_ = importlib.util.spec_from_file_location('dnd_image_hook', FW / 'tests' / 'battery_hook_image_test.py')
hook = importlib.util.module_from_spec(spec_)
spec_.loader.exec_module(hook)


def active_table():
    """The active rebase table: the last rebase_apply.TABLES entry whose file is in baseline/ (rebase_apply's own rule)."""
    s = importlib.util.spec_from_file_location('dnd_image_rebase_apply', FW / 'tools' / 'rebase_apply.py')
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    present = [entry for entry in m.TABLES if (FW / 'baseline' / entry[2]).is_file()]
    assert present, 'no rebase table in baseline/'
    return json.loads((FW / 'baseline' / present[-1][2]).read_text())


FLASH = hook.FLASH

SITES = {'Call site dnd_lottie': 'dnd_lottie_load', 'Call site dnd_refresh_ensure': 'dnd_refresh',
         'Call site dnd_refresh_lang': 'dnd_refresh'}
SITE_CALLEES = {'Call site dnd_lottie': 'stock_pack_load', 'Call site dnd_refresh_ensure': 'stock_dnd_refresh',
                'Call site dnd_refresh_lang': 'stock_dnd_refresh'}
# The stock function each site lies in: (its entry's distance before the site, its length, the SHA-256 of its stock bytes).
ENCLOSING = {'Call site dnd_lottie': (0x18, 96, '5b0792b54e2a41fb87f94f0cb99855cd5ad8ea6fd5495f28686c13208d34c876'),
             'Call site dnd_refresh_ensure': (0x2a, 50, '00292e5dd9db1283aab3e6f27f401ec0042dd23ed6744621630a385998debab2'),
             'Call site dnd_refresh_lang': (0x18, 30, '717681b87ba37f9d94e57572b2322cfbb5932256277267562e60a7e416589b72')}
# The callees: (length, SHA-256 of the stock bytes from the link.ld entry).
CALLEES = {'stock_dnd_refresh': (102, '09a5f587d54332780a1bccdb77c0f76f9dd4a11d51db010ee5b437556d9eea25'),
           'stock_pack_load': (540, '0b6240cb7302a9f83e8c6908a9b2b9f57b43e84d260e5cc7bfec291c2f1fe492')}
ALLOWED_CALLS = {'stock_dnd_refresh', 'stock_pack_load', 'tft_page_font', 'menu_text_font', 'native_align',
                 'tio_lv_label_get_text', 'tft_text_covered', 'tb_guard_on', 'i18n_manager', 'i18n_current_code'}
# The module's own helpers the hooks may call when the compiler keeps them out of line, each with the calls it may make.
HELPERS = {'dnd_language_covered': {'i18n_manager', 'i18n_current_code'}}


def link_ld():
    build = hook_build()
    return {k: v for k, v in build.link_symbols().items()}


def hook_build():
    s = importlib.util.spec_from_file_location('dnd_image_build', FW / 'build.py')
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    return m


def calls_in(image, lo, hi, starts):
    """(address, kind, target) of every BL / B.W / B<c>.W at the instruction starts in [lo, hi), in order."""
    out = []
    for a in sorted(x for x in starts if lo <= x < hi):
        got = hook.branch32(image, a)
        if got and got[0] in ('bl', 'b.w', 'b<c>.w'):
            out.append((a, got[0], got[1]))
    return out


def check(tree_zip, stock_zip, symbols, runs):
    image, stock = hook.ap(tree_zip), hook.ap(stock_zip)
    spec = json.loads((FW / 'build-inputs.json').read_text())
    linked = link_ld()
    module = (FLASH + len(stock) - 8, FLASH + len(image) - 8)
    in_module = lambda a: module[0] <= a < module[1]
    text, rodata, code_runs = runs
    assert text[0] == module[0] and text[1] <= rodata[0] and rodata[1] <= module[1], 'module.elf sections do not match the module'
    starts, data_runs = set(), []
    for lo, hi, kind in code_runs:
        if kind == 'd':
            data_runs.append((lo, hi))
            continue
        a = lo
        while a < hi:
            starts.add(a)
            a += 4 if hook.half(image, a) >> 11 in (0b11101, 0b11110, 0b11111) else 2
    decodes = lambda a: not in_module(a) or a in starts or any(lo <= a < hi for lo, hi in data_runs)
    for n in ('dnd_refresh', 'dnd_lottie_load'):
        assert n in symbols and in_module(symbols[n]), '%s is not a module symbol' % n

    # 1. the sites
    edits = {e['role']: e for e in spec['edits']}
    rows = {r['role']: r for r in spec.get('newOnly', {}).get('edits', [])}
    table = {r['role']: r for r in active_table()['edits']}
    sites = {}
    for role, target in SITES.items():
        e, r, t = edits.get(role), rows.get(role), table.get(role)
        assert e and e['kind'] == 'bl' and e['target'] == target and e['pad'] == 0, '%s: not a bl edit to %s' % (role, target)
        if r is not None:
            assert r['callee'] == SITE_CALLEES[role], '%s: the newOnly row names callee %s' % (role, r['callee'])
        else:
            assert t is not None and t['newAddress'] == e['address'] and t['newBefore'] == e['before'], \
                '%s: neither a newOnly row nor a row of the active rebase table at its address and before' % role
        site = int(e['address'], 16)
        callee = linked[SITE_CALLEES[role]] & ~1
        assert stock[site - FLASH:site - FLASH + 4].hex() == e['before'], '%s: stock bytes are not before' % role
        assert hook.branch32(stock, site) == ('bl', callee), '%s: stock does not BL %s' % (role, SITE_CALLEES[role])
        assert hook.branch32(image, site) == ('bl', symbols[target]), '%s: the built site does not BL %s' % (role, target)
        back, n, digest = ENCLOSING[role]
        lo = site - back - FLASH
        assert hashlib.sha256(stock[lo:lo + n]).hexdigest() == digest, '%s: the enclosing stock function is not the one pinned' % role
        diff = [FLASH + lo + k for k in range(n) if stock[lo + k] != image[lo + k]]
        assert diff == [site + k for k in range(4) if stock[site - FLASH + k] != image[site - FLASH + k]] and diff, \
            '%s: the enclosing function differs outside the site: %s' % (role, [hex(x) for x in diff])
        sites[site] = target
    # 2. the callees
    for name, (n, digest) in CALLEES.items():
        a = (linked[name] & ~1) - FLASH
        assert hashlib.sha256(stock[a:a + n]).hexdigest() == digest, '%s: stock bytes are not the ones pinned' % name
        assert image[a:a + n] == stock[a:a + n], '%s: changed in the built image' % name
    # 3. the bodies
    # a call target by the allowed name it is (link.ld gives some stock functions several names), else its symbol name
    allowed = {}
    for n in sorted(ALLOWED_CALLS):
        for a in (symbols.get(n), linked.get(n), symbols.get('__Thumbv7ABSLongThunk_' + n)):
            if a is not None:
                allowed[a & ~1] = n
    names = {v: k for k, v in symbols.items()}
    end_of = lambda s: min([v for v in symbols.values() if v > s] + [module[1]])
    body = {}
    helpers = {symbols[h] & ~1: h for h in HELPERS if h in symbols}
    for n in ('dnd_refresh', 'dnd_lottie_load') + tuple(sorted(helpers.values())):
        ok = {a: v for a, v in allowed.items() if v in HELPERS[n]} if n in HELPERS else {**allowed, **helpers}
        got = calls_in(image, symbols[n], end_of(symbols[n]), starts)
        body[n] = [(k, ok.get(t) or names.get(t) or hex(t)) for _, k, t in got]
        bad = [c for c, (_, _, t) in zip(body[n], got) if t not in ok]
        assert not bad, '%s calls %s' % (n, bad)
    assert body['dnd_refresh'] and body['dnd_refresh'][0][1] == 'stock_dnd_refresh', 'dnd_refresh does not call stock_dnd_refresh first: %s' % body['dnd_refresh']
    assert any(c[1] == 'stock_pack_load' for c in body['dnd_lottie_load']), 'dnd_lottie_load does not reach stock_pack_load'
    # 4. every way in
    watched = {symbols['dnd_refresh']: 'dnd_refresh', symbols['dnd_lottie_load']: 'dnd_lottie_load'}
    found = set()
    end = len(image) - 8
    for off in range(0, end - 3, 2):
        a = FLASH + off
        for got in ((hook.branch32(image, a), hook.branch16(image, a)) if decodes(a) else ()):
            if got and got[1] in watched:
                found.add((a, got[1]))
        if off % 4 == 0:
            word = struct.unpack_from('<I', image, off)[0]
            if word & ~1 in watched:
                found.add((a, 'pointer', word & ~1))
    want = {(s, symbols[t]) for s, t in sites.items()}
    assert found == want, 'ways into the hooks: %s, expected only the three sites' % sorted(
        ('%#x' % f[0],) + tuple(watched.get(x, x) for x in f[1:]) for f in found ^ want)
    return sites, body


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--zip', type=Path, required=True)
    parser.add_argument('--stock', type=Path, required=True)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin', type=Path)
    source.add_argument('--built', type=Path, help='a plain build of the tree already made (one StrixOS-*.zip, symbols.json, module.elf)')
    args = parser.parse_args()
    if args.built:
        symbols, runs = hook.built_symbols(args.zip.resolve(), args.built.resolve())
    else:
        symbols, runs = hook.build_symbols(args.zip.resolve(), args.stock.resolve(), args.llvm_bin.resolve() if args.llvm_bin else None)
    sites, body = check(args.zip, args.stock, symbols, runs)
    print('PASS dnd image: %s; stock_dnd_refresh and stock_pack_load unchanged and pinned; dnd_refresh calls %s; '
          'dnd_lottie_load calls %s;%s no other branch or stored pointer reaches either hook' % (
              ', '.join('BL %#x -> %s' % (s, t) for s, t in sorted(sites.items())),
              ' then '.join(n for _, n in body['dnd_refresh']), ', '.join(n for _, n in body['dnd_lottie_load']),
              ''.join(' %s calls %s;' % (h, ', '.join(n for _, n in body[h])) for h in sorted(HELPERS) if h in body)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
