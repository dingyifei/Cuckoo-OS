#!/usr/bin/env python3
"""Mutation cases for build-inputs.json newOnly, the 1.0.6.11-only stock rows (owner decision 2026-12-06): build.py
check_new_only, tools/rebase_apply.py new_only and --write, and tests/rebase_independent_test.py new_only_pins. Offline:
reads the two stock AP images of the 1.0.5.12 to 1.0.6.11 pair (the second from $TURBO_INPUTS) at their pinned hashes.

The fixture is a newOnly block that tools/new_only_block.py writes from the stock images for three board rows: the
BoardView constructor (a counterpart found), the backlight setter wrapper (no counterpart) and the constructor's call in
ensureBoardView (a call site). Every pinned byte comes from the images; the addresses below carry digit separators, so
this file holds no stock-window token. The fixture must pass every check, and each mutation must be refused by the
check named for it:
  - build.py: one byte of the stock AP changed (the pinned hash); a pin of a function with an identical twin (not
    unique); a pin under 16 bytes; a context window that starts inside an instruction, and a pin that ends inside one; a counterpart with an empty reason, and one without its fields; a link.ld address that
    is not the row's; a call site whose callee is another symbol; a context byte that is not the image's; an edit that is
    not its entry in edits; newOnly next to an emuOverlay; and a tree without newOnly reads nothing (link.ld included);
  - the independent test's own pin check: the twin pin, the two misaligned windows, the empty reason, the link.ld address, the callee, the context
    byte, and an oldBytes hash that is not the old image's;
  - rebase_apply: a newOnly symbol or edit role that the table has, and a newOnly block on the other base, are problems;
    --write refuses a tree with newOnly and leaves it as it was."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

FW = Path(__file__).resolve().parents[1]
CTOR, CTOR_OLD = 0x106a_ca51, 0x1068_cda5          # BoardView constructor, and its 1.0.5.12 counterpart
SETTER = 0x1062_0c27                                # backlight setter wrapper (level, trigger); none on 1.0.5.12
SITE, SITE_OLD = 0x106a_2ef8, 0x1068_4bda          # ensureBoardView's call of the constructor
TWIN = 0x105a_cb11                                  # the zh language test, which has an identical-code twin


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    build = load(FW/'build.py', 'new_only_build')
    rebase = load(FW/'tools/rebase_apply.py', 'new_only_rebase')
    tool = load(FW/'tools/new_only_block.py', 'new_only_tool')
    ind = load(FW/'tests/rebase_independent_test.py', 'new_only_independent')
    key = ('1.0.5.12', '1.0.6.11')
    cfg = ind.PAIRS[key]
    old_zip, new_zip = ind.ROOT/cfg['oldStock'], ind.new_stock_path(cfg)
    old = ind.Image(ind.load_ap(old_zip, cfg['oldAP']), key[0])
    new = ind.Image(ind.load_ap(new_zip, cfg['newAP']), key[1])
    ap = new.raw
    rows = {'note': 'fixture', 'linkld': [
        {'symbol': 'fx_ctor', 'address': hex(CTOR), 'what': 'BoardView constructor',
         'counterpart': {'old': hex(CTOR_OLD), 'refusedBy': 'fixture'}},
        {'symbol': 'fx_setter', 'address': hex(SETTER), 'what': 'backlight setter wrapper', 'counterpart': {'none': 'fixture'}}],
        'edits': [{'role': 'Fixture call site', 'address': hex(SITE), 'callee': 'fx_ctor',
                   'counterpart': {'old': hex(SITE_OLD), 'refusedBy': 'fixture'}}]}
    block = tool.block(rows, new_zip, old_zip)
    e = block['edits'][0]
    edit = {k: e[k] for k in ('offset', 'address', 'before', 'pad')}
    edit.update(role=e['role'], kind='bl', target='fixture_hook')
    spec = {'stockBase': key[1], 'stockAP': cfg['newAP'], 'edits': [edit], 'newOnly': block}
    linked = {'fx_ctor': CTOR, 'fx_setter': SETTER}
    fails = []

    def build_case(label, mutate, want, image=ap, links=None):
        s, l = copy.deepcopy(spec), dict(links or linked)
        mutate(s, l)
        try:
            n = build.check_new_only(s, image, l)
        except AssertionError as x:
            got = str(x)
            ok = want is not None and re.search(want, got)
            print('build.py     %-56s refused: %s' % (label, got))
            if not ok:
                fails.append('build.py: %s was refused, not by %r' % (label, want))
            return
        print('build.py     %-56s holds (%d rows)' % (label, n))
        if want is not None:
            fails.append('build.py: %s was not refused' % label)

    def ind_case(label, mutate, want):
        s = copy.deepcopy(spec)
        l = dict(linked)
        mutate(s, l)
        got = ind.new_only_pins(old, new, s['newOnly'], l, {x['role']: x for x in s['edits']}, cfg['newAP'])
        print('independent  %-56s %s' % (label, 'holds' if not got else 'refused: ' + '; '.join(got)))
        if want is None and got:
            fails.append('independent: %s was refused' % label)
        elif want is not None and not any(re.search(want, g) for g in got):
            fails.append('independent: %s was %s, not by %r' % (label, 'refused' if got else 'not refused', want))

    def twin(s, l):
        at = (TWIN & ~1) - build.FLASH
        s['newOnly']['linkld'].append({'symbol': 'fx_twin', 'address': hex(TWIN), 'bytes': ap[at:at + 16].hex(), 'what': 'twin',
                                       'counterpart': {'none': 'fixture'}})
        l['fx_twin'] = TWIN

    def misaligned(kind):
        """A window at the fixture sites that build.whole_window refuses for `kind` ('starts' or 'ends' inside an
        instruction): the context before the call site from its first misaligned start, or the constructor pin to its
        first length that splits an instruction."""
        site, ctor = SITE - build.FLASH, (CTOR & ~1) - build.FLASH
        for n in range(16, 66, 2):
            lo = site - n if kind == 'starts' else ctor
            why = build.whole_window(ap, lo, n)
            if why and kind in why:
                return ap[lo:lo + n].hex()
        raise SystemExit('no %s-inside window near the fixture' % kind)

    def mis_context(s, l):
        s['newOnly']['edits'][0]['context'][0] = misaligned('starts')

    def mis_pin(s, l):
        s['newOnly']['linkld'][0]['bytes'] = misaligned('ends')

    def setter_row(s):
        return next(r for r in s['newOnly']['linkld'] if r['symbol'] == 'fx_setter')

    flipped = bytearray(ap)
    flipped[len(ap) - 100] ^= 1
    build_case('the fixture', lambda s, l: None, None)
    build_case('one byte of the stock AP changed', lambda s, l: None, r'^newOnly: base and stockAP', image=bytes(flipped))
    build_case('a pin of a function with an identical twin', twin, r'not unique in the stock AP')
    build_case('a pin under 16 bytes', lambda s, l: setter_row(s).update(bytes=setter_row(s)['bytes'][:28]), r'stock bytes')
    build_case('a counterpart with an empty reason', lambda s, l: setter_row(s).update(counterpart={'none': ' '}), r'needs a reason')
    build_case('a counterpart without its fields', lambda s, l: s['newOnly']['linkld'][0]['counterpart'].pop('oldBytes'),
               r'counterpart must be')
    build_case('a link.ld address that is not the row\'s', lambda s, l: l.update(fx_ctor=CTOR + 2), r'is not \S+ in link.ld')
    build_case('a call site whose callee is another symbol', lambda s, l: s['newOnly']['edits'][0].update(callee='fx_setter'),
               r'does not reach fx_setter')
    build_case('a context byte that is not the image\'s',
               lambda s, l: s['newOnly']['edits'][0]['context'].__setitem__(0, '%02x' % (int(e['context'][0][:2], 16) ^ 1) + e['context'][0][2:]),
               r'context before')
    build_case('an edit that is not its entry in edits', lambda s, l: s['edits'][0].update(pad=1), r'is not its edit')
    build_case('a context window that starts inside an instruction', mis_context, r'context before is not whole instructions: it starts inside')
    build_case('a pin that ends inside an instruction', mis_pin, r'pin is not whole instructions: it ends inside')
    build_case('newOnly next to an emuOverlay', lambda s, l: s.update(emuOverlay={}), r'newOnly and emuOverlay')
    saved = build.link_symbols
    build.link_symbols = lambda *a: (_ for _ in ()).throw(AssertionError('link.ld read'))
    try:
        n = build.check_new_only({k: v for k, v in spec.items() if k != 'newOnly'}, ap)
        print('build.py     %-56s %s' % ('a tree without newOnly', 'reads nothing, 0 rows' if n == 0 else n))
        if n != 0:
            fails.append('build.py: a tree without newOnly counted %r rows' % n)
    except AssertionError as x:
        fails.append('build.py: a tree without newOnly took a new path: %s' % x)
    finally:
        build.link_symbols = saved

    ind_case('the fixture', lambda s, l: None, None)
    ind_case('a pin of a function with an identical twin', twin, r'masked pin occurs \d+ times')
    ind_case('a counterpart with an empty reason', lambda s, l: setter_row(s).update(counterpart={'none': ''}), r'no valid counterpart')
    ind_case('a link.ld address that is not the row\'s', lambda s, l: l.update(fx_ctor=CTOR + 2), r'^newOnly fx_ctor: link.ld has')
    ind_case('a call site whose callee is another symbol', lambda s, l: s['newOnly']['edits'][0].update(callee='fx_setter'),
             r'not a BL to fx_setter')
    ind_case('a context byte that is not the image\'s',
             lambda s, l: s['newOnly']['edits'][0]['context'].__setitem__(1, '%02x' % (int(e['context'][1][:2], 16) ^ 1) + e['context'][1][2:]),
             r'context after: the pinned')
    ind_case('a context window that starts inside an instruction', mis_context, r'context before: the pin at \S+ starts inside')
    ind_case('a pin that ends inside an instruction', mis_pin, r'^newOnly fx_ctor: the pinned \d+ bytes at \S+ end inside')
    ind_case('an oldBytes hash that is not the old image\'s',
             lambda s, l: s['newOnly']['linkld'][0]['counterpart'].__setitem__('oldBytes', [16, '0' * 64]), r'oldBytes do not hold')

    table = rebase.load_table(fw=FW)
    for label, mutate, want in (
            ('the fixture', lambda s: None, None),
            ('a newOnly symbol that the table has', lambda s: s['newOnly']['linkld'][0].update(symbol=table['linkld'][0]['symbol']), r'is a table symbol'),
            ('a newOnly edit role that the table has', lambda s: s['newOnly']['edits'][0].update(role=table['edits'][0]['role']), r'is a table role'),
            ('a newOnly block on the other base', lambda s: s['newOnly'].update(base=key[0]), r'newOnly is on')):
        s = copy.deepcopy(spec)
        mutate(s)
        got = rebase.new_only(s, table, key[1])[2]
        print('rebase_apply %-56s %s' % (label, 'holds' if not got else 'problem: ' + '; '.join(got)))
        if (want is None) != (not got) or (want and not any(re.search(want, g) for g in got)):
            fails.append('rebase_apply: %s gave %r' % (label, got))
    with tempfile.TemporaryDirectory(prefix='new-only-') as tmp:
        tree = Path(tmp)/'firmware'
        shutil.copytree(FW, tree, ignore=shutil.ignore_patterns('build', '__pycache__'))
        path = tree/'build-inputs.json'
        bi = json.loads(path.read_text())
        bi.pop('emuOverlay', None)   # so the refusal can only come from newOnly
        bi['newOnly'] = block
        path.write_text(json.dumps(bi, indent=2) + '\n')
        before = path.read_bytes()
        try:
            rebase.write(tree, table, key[0])
            fails.append('rebase_apply: --write of a newOnly tree did not refuse')
        except SystemExit as x:
            print('rebase_apply %-56s refused: %s' % ('--write of a newOnly tree', x))
            if 'newOnly' not in str(x):
                fails.append('rebase_apply: --write was refused for another reason: %s' % x)
        if path.read_bytes() != before:
            fails.append('rebase_apply: a refused --write changed build-inputs.json')
    if fails:
        print('FAIL\n  ' + '\n  '.join(fails))
        return 1
    print('newOnly PASS: the fixture (%d link.ld rows, %d edit, pins from the stock images) holds; build.py, the independent '
          'pin check and rebase_apply refuse each mutation by the check named for it, --write refuses, and a tree without '
          'newOnly reads nothing' % (len(block['linkld']), len(block['edits'])))
    return 0


if __name__ == '__main__':
    sys.exit(main())
