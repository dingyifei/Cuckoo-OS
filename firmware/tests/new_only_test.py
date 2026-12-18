#!/usr/bin/env python3
"""Mutation cases for build-inputs.json newOnly, the base-only stock rows (owner decision 2026-12-06): build.py
check_new_only, check_counterpart and its routes, displaced_pi and check_trampolines (and build()'s call of it),
tools/new_only_block.py, tools/rebase_apply.py new_only and --write, and tests/rebase_independent_test.py
new_only_pins, displaced_problem, new_only_probe and reviewedEntries. Offline: reads the two stock AP images of the
1.0.5.12 to 1.0.6.11 pair and, for the probe and reviewed-entry groups, of the 1.0.6.11 to 1.0.7.22 pair (all but the
1.0.5.12 one from $TURBO_INPUTS), each at its pinned hash.

The fixture is a newOnly block that tools/new_only_block.py writes from the stock images for three board rows: the
BoardView constructor (a counterpart found), the backlight setter wrapper (no counterpart) and the constructor's call in
ensureBoardView (a call site); and for two entry trampolines (kind bw) with their resume rows: the gauge keep-alive (one
BL caller; a counterpart found) and the reset worker's timer callback (a stored pointer, no BL caller; no counterpart).
Every pinned byte comes from the images; the addresses below carry digit separators, so this file holds no
stock-window token. The instruction encodings of the position-independence group are written here, not read from an
image. The fixture must pass every check, and each mutation must be refused by the check named for it:
  - build.py: one byte of the stock AP changed (the pinned hash); a pin of a function with an identical twin (not
    unique); a pin under 16 bytes; a context window that starts inside an instruction, and a pin that ends inside one; a
    counterpart with an empty reason, and one without its fields; a link.ld address that is not the row's; a call site
    whose callee is another symbol; a context byte that is not the image's; an edit that is not its entry in edits;
    newOnly next to an emuOverlay; and a tree without newOnly reads nothing (link.ld included). Entry trampolines: a
    before that is not the image's; a prologue that reads the PC (a called function whose first instruction is an LDR
    literal); no resume row, and one at the entry + 7; a pointer kept only in the .data image holds, each entry proof
    where it does not hold is refused, and one of another kind; a pin under 16 bytes, one of a function with an identical twin, and one that ends inside an instruction; an
    edit of kind bl; pad 1; an entry proof on a role that is not an Entry trampoline. Routes, with the base exemption lifted: a found counterpart without
    routes, one route, two equal routes (and two equal but for case), a route without its citation, with a blank
    source, another citation letter or the citation not at the end, a resume row with routes of its own or another
    old address than its edit's + 5, a resume row with a counterpart when its edit has none and with none when its edit
    has one; on the exempt base routes stay optional, and are checked when given; 1.0.6.11 is the one exempt base, and
    on a 1.0.7.22 block (the hide entry fixture below) a found counterpart without routes is refused;
  - position independence: each refused instruction class through build.py displaced_pi and the independent test's
    displaced_problem alike, and the allowed ones through both; a stored pointer counts at an aligned offset only, in
    both pointer scans; every table trampoline of this tree passes
    check_trampolines; one whose displaced bytes read the PC is refused by it, and by build() before build() makes its
    output folder or compiles (the tree-state checks before it are stubbed, so the case does not depend on the tree);
  - tools/new_only_block.py: an entry trampoline whose bytes read the PC, one without its resume row, an entry proof
    that does not hold, and a found counterpart with one route, or none, on a base that needs routes (1.0.7.22);
  - the independent test's own pin check: the twin pin, the two misaligned windows, the empty reason, the link.ld
    address, the callee, the context byte, and an oldBytes hash that is not the old image's; for entry trampolines the
    before, the prologue that reads the PC, the missing resume row, a pointer kept only in the .data image (holds), both
    entry proofs, the twin pin, the pin that ends inside an instruction and an odd counterpart; routes that are one string;
  - the independent probe, on a minimal old tree (only the rows probed, so a derivation takes seconds): an entry
    trampoline's counterpart derives to its newOnly address, and one whose counterpart is another entry is refused; on
    the 1.0.6.11 to 1.0.7.22 pair, the menu hide entry's counterpart derives to its newOnly address through the pair's
    reviewed entry, and is refused with the entry disabled, and a link row whose symbol the old tree also has (a row
    carried from the old table) is probed under its own probe name; run() (derive-only) resolves the old tree's own
    hide row through the entry, and to the wrong address without it;
  - reviewedEntries, case by case on the 1.0.6.11 to 1.0.7.22 pair: the entry applies to the row as the derivation
    leaves it, and refuses it (the row then fails) with a forward window, a caller vote (call or t2site), another
    edge, an old caller list that is not complete, a new one that is not the image's, or a listed caller that is a B.W;
    a disabled t2site's placeholder is no vote; a row that derives elsewhere, or already derives to the entry, is left
    alone; disabled, it does nothing; an entry at no edit row fails;
  - rebase_apply: a newOnly symbol or edit role that the table has, a newOnly block on the other base, and a row that
    the table retires from the old tree (a carried row: an edit, a link.ld row, a resume row) re-declared with no
    counterpart, are problems; --write refuses a tree with newOnly and leaves it as it was;
  - the tree's own newOnly block (S4: 1.0.7.22), without a build: build.py check_new_only holds it against the stock AP
    of the tree's base; on a temp copy of the tree, rebase_apply --check (problems) and --check --stock (check_stock)
    hold it, and refuse a newOnly edit whose kind is flipped (bw to bl), one byte of an entry trampoline row's pin, and
    one byte of a call site row's context after; an entry trampoline row with its entry key dropped (neither entry nor
    context) and one given a call site's context as well (both), each through --check and --check --stock separately;
    and its pin cut to its before, and a call site row's context after emptied (both shorter than build.py's
    NEW_ONLY_PIN). A tree without a block prints that it has none."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import struct
import sys
import tempfile

FW = Path(__file__).resolve().parents[1]
CTOR, CTOR_OLD = 0x106a_ca51, 0x1068_cda5          # BoardView constructor, and its 1.0.5.12 counterpart
SETTER = 0x1062_0c27                                # backlight setter wrapper (level, trigger); none on 1.0.5.12
SITE, SITE_OLD = 0x106a_2ef8, 0x1068_4bda          # ensureBoardView's call of the constructor
TWIN = 0x105a_cb11                                  # the zh language test, which has an identical-code twin
KEEP, KEEP_OLD = 0x1061_ccf0, 0x1062_5ef0          # the gauge keep-alive entry (one BL caller), and its 1.0.5.12 one
RESET = 0x105a_a8e8                                 # the reset worker's timer callback (a stored pointer only)
LDR_FIRST = 0x1042_d2b0                             # a called function whose first instruction is an LDR literal
MESSAGE = 0x105b_b510                               # the remote message handler: no BL caller, one pointer, in .data
ROUTES = ['fixture route one (m, this test)', 'fixture route two (c, this test)']
# Thumb encodings written here (not image bytes): 4 displaced bytes each, refused with the class named, or allowed
REFUSED = {'ldr literal': '014b00bf', 'adr': '02a000bf', 'add rd, pc': '784400bf', 'mov rd, pc': '784600bf',
           'bx lr': '704700bf', 'b': '00e000bf', 'b<c>': '00d000bf', 'cbz': '00b100bf', 'it': '08bf00bf',
           'pop {pc}': '10bd00bf', 'bl': 'fff7feff', 'b.w': 'fff7febf', 'b<c>.w': '00f00080', 'ldr.w literal': 'dff80800',
           'ldrd literal': 'dfe90201', 'vldr literal': '9fed020a', 'adr.w (addw)': '0ff20800', 'adr.w (subw)': 'aff20800',
           'tbb': 'd0e801f0', 'ldr.w pc': 'd0f800f0', 'pop.w {pc}': 'bde81080', 'split 32-bit': 'b0b52de9', 'odd': 'b0b500'}
ALLOWED = {'push; mov': '10b50446', 'push.w': '2de93040', 'mov.w #imm': '4ff00100', 'mrs': 'eff31080',
           'ldr imm5': '486800bf', 'nop; nop': '00bf00bf', 'sub sp': '82b000bf', 'pld': '90f800f0'}


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def minimal_tree(dest, old, link=None):
    """An old tree for new_only_probe with no rows of its own but `link` ({symbol: value}): the probe then derives only
    the rows it adds, and those."""
    fw = dest/'firmware'
    (fw/'tests').mkdir(parents=True)
    module = hex(len(old.raw) - 8 + 0x1019_0000)
    (fw/'link.ld').write_text(''.join('%s = %s;\n' % (k, hex(v)) for k, v in (link or {}).items()) + '. = %s;\n' % module)
    (fw/'build-inputs.json').write_text(json.dumps({'moduleVA': module, 'edits': []}))
    (fw/'tests/stock_abi_test.py').write_text('')
    (fw/'trampolines.S').write_text('')
    return fw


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
         'counterpart': {'old': hex(CTOR_OLD), 'refusedBy': 'fixture', 'routes': ROUTES}},
        {'symbol': 'fx_setter', 'address': hex(SETTER), 'what': 'backlight setter wrapper', 'counterpart': {'none': 'fixture'}},
        {'symbol': 'resume_fx_call', 'address': hex(KEEP + 5), 'what': 'resume of the keep-alive entry',
         'counterpart': {'old': hex(KEEP_OLD + 5), 'refusedBy': 'fixture'}},
        {'symbol': 'resume_fx_ptr', 'address': hex(RESET + 5), 'what': 'resume of the timer callback', 'counterpart': {'none': 'fixture'}}],
        'edits': [{'role': 'Fixture call site', 'address': hex(SITE), 'callee': 'fx_ctor',
                   'counterpart': {'old': hex(SITE_OLD), 'refusedBy': 'fixture', 'routes': ROUTES}},
                  {'role': 'Entry trampoline fx_call', 'address': hex(KEEP), 'entry': 'call',
                   'counterpart': {'old': hex(KEEP_OLD), 'refusedBy': 'fixture', 'routes': ROUTES}},
                  {'role': 'Entry trampoline fx_ptr', 'address': hex(RESET), 'entry': 'pointer', 'counterpart': {'none': 'fixture'}}]}
    block = tool.block(rows, new_zip, old_zip)
    e = block['edits'][0]
    edits = []
    for row in block['edits']:
        edit = {k: row[k] for k in ('offset', 'address', 'before', 'pad')}
        edit.update(role=row['role'], kind='bw' if 'entry' in row else 'bl', target='fixture_hook')
        edits.append(edit)
    spec = {'stockBase': key[1], 'stockAP': cfg['newAP'], 'edits': edits, 'newOnly': block}
    linked = {'fx_ctor': CTOR, 'fx_setter': SETTER, 'resume_fx_call': KEEP + 5, 'resume_fx_ptr': RESET + 5}
    fails = []

    def build_case(label, mutate, want, image=ap, links=None, base_spec=None):
        s, l = copy.deepcopy(base_spec or spec), dict(links or linked)
        mutate(s, l)
        try:
            n = build.check_new_only(s, image, l)
        except AssertionError as x:
            got = str(x)
            ok = want is not None and re.search(want, got)
            print('build.py     %-60s refused: %s' % (label, got))
            if not ok:
                fails.append('build.py: %s was refused, not by %r' % (label, want))
            return
        print('build.py     %-60s holds (%d rows)' % (label, n))
        if want is not None:
            fails.append('build.py: %s was not refused' % label)

    def ind_case(label, mutate, want):
        s = copy.deepcopy(spec)
        l = dict(linked)
        mutate(s, l)
        got = ind.new_only_pins(old, new, s['newOnly'], l, {x['role']: x for x in s['edits']}, cfg['newAP'])
        print('independent  %-60s %s' % (label, 'holds' if not got else 'refused: ' + '; '.join(got)))
        if want is None and got:
            fails.append('independent: %s was refused' % label)
        elif want is not None and not any(re.search(want, g) for g in got):
            fails.append('independent: %s was %s, not by %r' % (label, 'refused' if got else 'not refused', want))

    def twin(s, l):
        at = (TWIN & ~1) - build.FLASH
        s['newOnly']['linkld'].append({'symbol': 'fx_twin', 'address': hex(TWIN), 'bytes': ap[at:at + 16].hex(), 'what': 'twin',
                                       'counterpart': {'none': 'fixture'}})
        l['fx_twin'] = TWIN

    def add_entry(s, l, name, address, entry='call', pin=None):
        """An entry trampoline row, its resume row and its edit, written straight from the image (no tool checks)."""
        at = address - build.FLASH
        role, resume = 'Entry trampoline ' + name, 'resume_' + name
        data = ap[at:at + pin] if pin else tool.unique_window(build, ap, at, True)
        s['newOnly']['edits'].append({'role': role, 'offset': hex(at), 'address': hex(address), 'before': ap[at:at + 4].hex(),
                                      'pad': 0, 'entry': entry, 'bytes': data.hex(), 'counterpart': {'none': 'fixture'}})
        s['newOnly']['linkld'].append({'symbol': resume, 'address': hex(address + 5), 'what': 'fixture',
                                       'bytes': tool.unique_window(build, ap, at + 4, True).hex(), 'counterpart': {'none': 'fixture'}})
        s['edits'].append({'role': role, 'kind': 'bw', 'offset': hex(at), 'address': hex(address), 'before': ap[at:at + 4].hex(),
                           'pad': 0, 'target': 'fixture_hook'})
        l[resume] = address + 5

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

    def mis_entry_pin(s, l):
        at = KEEP - build.FLASH
        n = next(n for n in range(16, 66, 2) if 'ends inside' in (build.whole_window(ap, at, n) or ''))
        row(s, 'Entry trampoline fx_call')['bytes'] = ap[at:at + n].hex()

    def mis_context(s, l):
        s['newOnly']['edits'][0]['context'][0] = misaligned('starts')

    def mis_pin(s, l):
        s['newOnly']['linkld'][0]['bytes'] = misaligned('ends')

    def row(s, name):
        return next(r for r in s['newOnly']['linkld'] + s['newOnly']['edits'] if name in (r.get('symbol'), r.get('role')))

    def edit_of(s, role):
        return next(x for x in s['edits'] if x['role'] == role)

    def flip(text):
        return '%02x' % (int(text[:2], 16) ^ 1) + text[2:]

    def both(name, **kw):
        """Set fields on a newOnly edit and on its entry in edits alike."""
        def mutate(s, l):
            x, y = row(s, name), edit_of(s, name)
            x.update(kw)
            y.update(kw)
        return mutate

    def bad_before(s, l):
        for x in (row(s, 'Entry trampoline fx_call'), edit_of(s, 'Entry trampoline fx_call')):
            x['before'] = flip(x['before'])

    def drop(name):
        return lambda s, l: s['newOnly']['linkld'].remove(row(s, name))

    flipped = bytearray(ap)
    flipped[len(ap) - 100] ^= 1
    build_case('the fixture', lambda s, l: None, None)
    build_case('one byte of the stock AP changed', lambda s, l: None, r'^newOnly: base and stockAP', image=bytes(flipped))
    build_case('a pin of a function with an identical twin', twin, r'not unique in the stock AP')
    build_case('a pin under 16 bytes', lambda s, l: row(s, 'fx_setter').update(bytes=row(s, 'fx_setter')['bytes'][:28]), r'stock bytes')
    build_case('a counterpart with an empty reason', lambda s, l: row(s, 'fx_setter').update(counterpart={'none': ' '}), r'needs a reason')
    build_case('a counterpart without its fields', lambda s, l: s['newOnly']['linkld'][0]['counterpart'].pop('oldBytes'),
               r'counterpart must be')
    build_case('a link.ld address that is not the row\'s', lambda s, l: l.update(fx_ctor=CTOR + 2), r'is not \S+ in link.ld')
    build_case('a call site whose callee is another symbol', lambda s, l: s['newOnly']['edits'][0].update(callee='fx_setter'),
               r'does not reach fx_setter')
    build_case('a context byte that is not the image\'s',
               lambda s, l: s['newOnly']['edits'][0]['context'].__setitem__(0, flip(e['context'][0])), r'context before')
    build_case('an edit that is not its entry in edits', lambda s, l: s['edits'][0].update(pad=1), r'is not its edit')
    build_case('a context window that starts inside an instruction', mis_context, r'context before is not whole instructions: it starts inside')
    build_case('a pin that ends inside an instruction', mis_pin, r'pin is not whole instructions: it ends inside')
    build_case('newOnly next to an emuOverlay', lambda s, l: s.update(emuOverlay={}), r'newOnly and emuOverlay')
    # entry trampolines (kind bw)
    build_case('entry: a before that is not the image\'s', bad_before, r'newOnly edit Entry trampoline fx_call before')
    build_case('entry: a prologue that reads the PC (an LDR literal)', lambda s, l: add_entry(s, l, 'fx_ldr', LDR_FIRST),
               r'fx_ldr: the displaced bytes are not position independent: an LDR \(literal\) at \+0')
    build_case('entry: no resume row', drop('resume_fx_ptr'), r'fx_ptr: needs its resume row resume_fx_ptr at its address \+ 5')
    build_case('entry: the resume row at the entry + 7',
               lambda s, l: (row(s, 'resume_fx_call').update(address=hex(KEEP + 7)), l.update(resume_fx_call=KEEP + 7)),
               r'fx_call: needs its resume row resume_fx_call at its address \+ 5')
    build_case('entry: a pointer kept only in the .data image', lambda s, l: add_entry(s, l, 'fx_data', MESSAGE, entry='pointer'), None)
    build_case('entry: call proof on an entry no BL reaches', lambda s, l: row(s, 'Entry trampoline fx_ptr').update(entry='call'),
               r'fx_ptr: no entry proof')
    build_case('entry: pointer proof on an entry no word stores', lambda s, l: row(s, 'Entry trampoline fx_call').update(entry='pointer'),
               r'fx_call: no entry proof')
    build_case('entry: a proof of another kind', lambda s, l: row(s, 'Entry trampoline fx_call').update(entry='vtable'),
               r'fx_call: no entry proof')
    build_case('entry: a pin under 16 bytes',
               lambda s, l: row(s, 'Entry trampoline fx_call').update(bytes=row(s, 'Entry trampoline fx_call')['bytes'][:28]),
               r'Entry trampoline fx_call stock bytes')
    build_case('entry: a pin of a function with an identical twin', lambda s, l: add_entry(s, l, 'fx_twin', TWIN & ~1, pin=16),
               r'Entry trampoline fx_twin: the pinned bytes are not unique')
    build_case('entry: a pin that ends inside an instruction', mis_entry_pin,
               r'Entry trampoline fx_call: the pin is not whole instructions: it ends inside')
    build_case('entry: its edit is kind bl', lambda s, l: edit_of(s, 'Entry trampoline fx_call').update(kind='bl'),
               r'fx_call is not its edit \(kind bw\)')
    build_case('entry: pad 1', both('Entry trampoline fx_call', pad=1), r'newOnly edit Entry trampoline fx_call before')
    build_case('entry: an entry proof on another role', both('Entry trampoline fx_ptr', role='Fixture entry'),
               r'Fixture entry: a row with an entry proof must be an Entry trampoline')
    # routes: the rule with the 1.0.6.11 exemption lifted, then on the exempt base
    exempt = build.NEW_ONLY_ROUTES_EXEMPT
    build.NEW_ONLY_ROUTES_EXEMPT = {}
    try:
        build_case('routes required: the fixture', lambda s, l: None, None)
        build_case('routes required: a found counterpart without routes', lambda s, l: row(s, 'fx_ctor')['counterpart'].pop('routes'),
                   r'fx_ctor: a counterpart found needs its routes')
        build_case('routes required: one route', lambda s, l: row(s, 'Entry trampoline fx_call')['counterpart'].update(routes=ROUTES[:1]),
                   r'at least two distinct routes')
        build_case('routes required: two equal routes',
                   lambda s, l: row(s, 'Fixture call site')['counterpart'].update(routes=[ROUTES[0], ROUTES[0].replace(' ', '  ')]),
                   r'at least two distinct routes')
        build_case('routes required: a route without its citation',
                   lambda s, l: row(s, 'fx_ctor')['counterpart'].update(routes=[ROUTES[0], 'fixture route two']), r'ends in its citation')
        build_case('routes required: two routes equal but for case',
                   lambda s, l: row(s, 'fx_ctor')['counterpart'].update(routes=[ROUTES[0], ROUTES[0].replace('fixture', 'Fixture')]),
                   r'at least two distinct routes')
        for label, route in (('a citation with a blank source', 'fixture route two (c, )'),
                             ('a citation letter that is not m, c or d', 'fixture route two (x, this test)'),
                             ('a citation that is not at the end', 'fixture route two (c, this test) and more')):
            build_case('routes required: ' + label,
                       lambda s, l, route=route: row(s, 'fx_ctor')['counterpart'].update(routes=[ROUTES[0], route]), r'ends in its citation')
        build_case('routes required: a resume row with routes of its own',
                   lambda s, l: row(s, 'resume_fx_call')['counterpart'].update(routes=ROUTES), r'resume_fx_call: a resume row is carried with its edit')
        build_case('routes required: a resume row whose old is not its edit\'s + 5',
                   lambda s, l: row(s, 'resume_fx_call')['counterpart'].update(old=hex(KEEP_OLD + 7)), r'resume_fx_call: a resume row is carried')
        build_case('routes required: a resume row found while its edit has none',
                   lambda s, l: row(s, 'resume_fx_ptr').update(counterpart={'old': hex(RESET + 5), 'oldBytes': [16, '0' * 64], 'refusedBy': 'fixture'}),
                   r'resume_fx_ptr: a resume row is carried')
        build_case('routes required: a resume row with none while its edit has one',
                   lambda s, l: row(s, 'resume_fx_call').update(counterpart={'none': 'fixture'}), r'resume_fx_call: a resume row is carried')
    finally:
        build.NEW_ONLY_ROUTES_EXEMPT = exempt
    build_case('exempt base: a found counterpart without routes', lambda s, l: row(s, 'fx_ctor')['counterpart'].pop('routes'), None)
    build_case('exempt base: routes given are still checked', lambda s, l: row(s, 'fx_ctor')['counterpart'].update(routes=ROUTES[:1]),
               r'at least two distinct routes')
    print('build.py     %-60s %s' % ('the bases exempt from routes', ', '.join(sorted(build.NEW_ONLY_ROUTES_EXEMPT))))
    if set(build.NEW_ONLY_ROUTES_EXEMPT) != {'1.0.6.11'}:
        fails.append('build.py: the bases exempt from routes are %s, not 1.0.6.11 alone' % sorted(build.NEW_ONLY_ROUTES_EXEMPT))
    saved = build.link_symbols
    build.link_symbols = lambda *a: (_ for _ in ()).throw(AssertionError('link.ld read'))
    try:
        n = build.check_new_only({k: v for k, v in spec.items() if k != 'newOnly'}, ap)
        print('build.py     %-60s %s' % ('a tree without newOnly', 'reads nothing, 0 rows' if n == 0 else n))
        if n != 0:
            fails.append('build.py: a tree without newOnly counted %r rows' % n)
    except AssertionError as x:
        fails.append('build.py: a tree without newOnly took a new path: %s' % x)
    finally:
        build.link_symbols = saved

    # position independence: both decoders on the same encodings
    pad = bytes(0x1000)
    for label, text, want in [(k, v, True) for k, v in REFUSED.items()] + [(k, v, False) for k, v in ALLOWED.items()]:
        raw = bytes.fromhex(text)
        img = ind.Image(pad + raw + bytes(16), 'pi')
        got_build, got_ind = build.displaced_pi(raw), ind.displaced_problem(img, ind.FLASH + 0x1000, ind.FLASH + 0x1000 + len(raw))
        print('pi           %-60s build.py: %s; independent: %s' % (label, got_build, got_ind))
        if bool(got_build) != want or bool(got_ind) != want:
            fails.append('position independence: %s should be %s by both decoders' % (label, 'refused' if want else 'allowed'))
    word = struct.pack('<I', 0x1019_1001)
    for label, raw, want in (('a pointer word at an aligned offset', bytes(4) + word + bytes(2), True),
                             ('the same word at an unaligned offset only', bytes(2) + word + bytes(4), False)):
        got_build = build.entry_proof(raw, 0x1019_1000, 'pointer')
        got_ind = bool(ind.stored_words(ind.Image(pad + raw, 'proof'), 0x1019_1001))
        print('proof        %-60s build.py %s, independent %s' % (label, got_build, got_ind))
        if got_build != want or got_ind != want:
            fails.append('entry proof: %s should %s' % (label, 'hold' if want else 'not hold'))
    tree = json.loads((FW/'build-inputs.json').read_text())
    n_tramp = build.check_trampolines(tree)
    print('trampolines  %-60s holds (%d entry trampolines)' % ('every entry trampoline of this tree', n_tramp))
    at = LDR_FIRST - build.FLASH
    bad = copy.deepcopy(tree)
    first = next(x for x in bad['edits'] if x['role'].startswith('Entry trampoline '))
    first['before'] = ap[at:at + 4].hex()
    bad.pop('newOnly', None)
    try:
        build.check_trampolines(bad)
        fails.append('check_trampolines: a table trampoline that reads the PC was not refused')
    except AssertionError as x:
        print('trampolines  %-60s refused: %s' % ('a table trampoline whose displaced bytes read the PC', x))
        if 'not position independent: an LDR (literal)' not in str(x):
            fails.append('check_trampolines: refused for another reason: %s' % x)
    stubs = {'load_spec': lambda repin=False: copy.deepcopy(bad), 'rebase_state': lambda root=None: build.stock_base(bad),
             'tree_module_start': lambda root=None: None}
    saved = {k: getattr(build, k) for k in stubs}
    with tempfile.TemporaryDirectory(prefix='new-only-build-') as tmp:
        out = Path(tmp)/'out'
        try:
            for k, v in stubs.items():
                setattr(build, k, v)
            build.build(build.stock_zip_path(build.stock_base(bad)), Path(tmp)/'no-llvm', out)
            fails.append('build(): a table trampoline that reads the PC was not refused')
        except Exception as x:   # the stubbed tree has no toolchain: getting past the check fails at the first compile
            print('build()      %-60s refused: %s%s' % ('the same tree', x, '' if not out.exists() else ' (AFTER making its output)'))
            if not isinstance(x, AssertionError) or 'not position independent' not in str(x) or out.exists():
                fails.append('build(): not refused by the trampoline check before its output folder: %r' % x)
        finally:
            for k, v in saved.items():
                setattr(build, k, v)

    # the block tool on entry trampolines and routes
    def tool_case(label, mutate, want, base_rows=rows, zips=(new_zip, old_zip)):
        r = copy.deepcopy(base_rows)
        mutate(r)
        try:
            tool.block(r, *zips)
            fails.append('new_only_block: %s was not refused' % label)
        except (AssertionError, SystemExit) as x:
            print('tool         %-60s refused: %s' % (label, x))
            if not re.search(want, str(x)):
                fails.append('new_only_block: %s was refused, not by %r' % (label, want))

    def tool_ldr(r):
        r['edits'].append({'role': 'Entry trampoline fx_ldr', 'address': hex(LDR_FIRST), 'entry': 'call', 'counterpart': {'none': 'fixture'}})
        r['linkld'].append({'symbol': 'resume_fx_ldr', 'address': hex(LDR_FIRST + 5), 'what': 'fixture', 'counterpart': {'none': 'fixture'}})

    tool_case('entry: a prologue that reads the PC', tool_ldr, r'fx_ldr: the 4 bytes at \S+ are not position independent')
    tool_case('entry: no resume row', lambda r: r['linkld'].pop(), r'fx_ptr: the row list needs resume_fx_ptr')
    tool_case('entry: an entry proof that does not hold', lambda r: r['edits'][2].update(entry='call'), r"fx_ptr: no 'call' entry proof")

    ind_case('the fixture', lambda s, l: None, None)
    ind_case('a pin of a function with an identical twin', twin, r'masked pin occurs \d+ times')
    ind_case('a counterpart with an empty reason', lambda s, l: row(s, 'fx_setter').update(counterpart={'none': ''}), r'no valid counterpart')
    ind_case('a link.ld address that is not the row\'s', lambda s, l: l.update(fx_ctor=CTOR + 2), r'^newOnly fx_ctor: link.ld has')
    ind_case('a call site whose callee is another symbol', lambda s, l: s['newOnly']['edits'][0].update(callee='fx_setter'),
             r'not a BL to fx_setter')
    ind_case('a context byte that is not the image\'s',
             lambda s, l: s['newOnly']['edits'][0]['context'].__setitem__(1, flip(e['context'][1])), r'context after: the pinned')
    ind_case('a context window that starts inside an instruction', mis_context, r'context before: the pin at \S+ starts inside')
    ind_case('a pin that ends inside an instruction', mis_pin, r'^newOnly fx_ctor: the pinned \d+ bytes at \S+ end inside')
    ind_case('an oldBytes hash that is not the old image\'s',
             lambda s, l: s['newOnly']['linkld'][0]['counterpart'].__setitem__('oldBytes', [16, '0' * 64]), r'oldBytes do not hold')
    ind_case('routes that are one string', lambda s, l: row(s, 'fx_ctor')['counterpart'].update(routes=ROUTES[:1]),
             r'fx_ctor: its routes are not two or more distinct strings')
    ind_case('entry: a before that is not the image\'s', bad_before, r'fx_call\': the before is not the new image')
    ind_case('entry: a prologue that reads the PC (an LDR literal)', lambda s, l: add_entry(s, l, 'fx_ldr', LDR_FIRST),
             r'fx_ldr\': the displaced bytes would read the PC')
    ind_case('entry: no resume row', drop('resume_fx_ptr'), r'fx_ptr\': the block has no resume_fx_ptr')
    ind_case('entry: a pointer kept only in the .data image', lambda s, l: add_entry(s, l, 'fx_data', MESSAGE, entry='pointer'), None)
    ind_case('entry: call proof on an entry no BL reaches', lambda s, l: row(s, 'Entry trampoline fx_ptr').update(entry='call'),
             r"fx_ptr': no 'call' entry proof")
    ind_case('entry: pointer proof on an entry no word stores', lambda s, l: row(s, 'Entry trampoline fx_call').update(entry='pointer'),
             r"fx_call': no 'pointer' entry proof")
    ind_case('entry: a pin of a function with an identical twin', lambda s, l: add_entry(s, l, 'fx_twin', TWIN & ~1, pin=16),
             r"edit 'Entry trampoline fx_twin': the masked pin occurs \d+ times")
    ind_case('entry: a pin that ends inside an instruction', mis_entry_pin,
             r"edit 'Entry trampoline fx_call': the pinned \d+ bytes at \S+ end inside")
    ind_case('entry: an odd counterpart', lambda s, l: row(s, 'Entry trampoline fx_call')['counterpart'].update(old=hex(KEEP_OLD + 1)),
             r'fx_call: an entry\'s counterpart \S+ is odd')

    # the independent probe, on minimal old trees
    def probe_case(label, pair_cfg, images, fw, block_rows, want, disabled=frozenset()):
        problems, lines = ind.new_only_probe(fw, images[0], images[1], pair_cfg, None, disabled, block_rows)
        shown = '; '.join(problems) or next((x for x in lines if re.fullmatch(want[1], x)), '; '.join(lines))
        print('probe        %-60s %s' % (label, shown))
        if want[0] == 'line' and (problems or not any(re.fullmatch(want[1], x) for x in lines)):
            fails.append('probe: %s gave %s / %s' % (label, problems, lines))
        if want[0] == 'refused' and not any(re.search(want[1], x) for x in problems):
            fails.append('probe: %s was not refused by %r: %s / %s' % (label, want[1], problems, lines))

    small = {'linkld': [copy.deepcopy(row(spec, 'resume_fx_call'))], 'edits': [copy.deepcopy(row(spec, 'Entry trampoline fx_call'))]}
    other = copy.deepcopy(small)
    other['edits'][0]['counterpart']['old'] = hex(cfg['addedEdits']['Entry trampoline can_wakeup'][0])
    with tempfile.TemporaryDirectory(prefix='new-only-probe-') as tmp:
        fw = minimal_tree(Path(tmp)/'a', old)
        probe_case('entry: its counterpart derives to its address', {'stringChanges': {}}, (old, new), fw, small,
                   ('line', r'newOnly Entry trampoline fx_call: its 1\.0\.5\.12 counterpart \S+ derives to %s' % hex(KEEP)))
        probe_case('entry: a counterpart that is another entry', {'stringChanges': {}}, (old, new), fw, other,
                   ('refused', r'^newOnly Entry trampoline fx_call: the counterpart \S+ derives to \S+, not %s$' % hex(KEEP)))
        key22 = ('1.0.6.11', '1.0.7.22')
        cfg22 = ind.PAIRS[key22]
        zips22 = (ind.new_stock_path(cfg22), ind.new_stock_path(cfg22, 'oldStock'))
        old22 = ind.Image(ind.load_ap(zips22[1], cfg22['oldAP']), key22[0])
        new22 = ind.Image(ind.load_ap(zips22[0], cfg22['newAP']), key22[1])
        (at22, entry), = cfg22['reviewedEntries'].items()
        rows22 = {'note': 'fixture', 'linkld': [{'symbol': 'resume_fx_hide', 'address': hex(entry['new'] + 5), 'what': 'fixture',
                                                 'counterpart': {'old': hex(at22 + 5), 'refusedBy': 'fixture'}},
                                                {'symbol': 'fx_edge', 'address': hex(entry['edge'][1] | 1), 'what': 'the edge callee',
                                                 'counterpart': {'old': hex(entry['edge'][0] | 1), 'refusedBy': 'fixture', 'routes': ROUTES}}],
                  'edits': [{'role': 'Entry trampoline fx_hide', 'address': hex(entry['new']), 'entry': 'call',
                             'counterpart': {'old': hex(at22), 'refusedBy': 'fixture', 'routes': ROUTES}}]}
        block22 = tool.block(rows22, *zips22)
        tool_case('routes: one route on a base that needs routes',
                  lambda r: r['edits'][0]['counterpart'].update(routes=ROUTES[:1]), r'at least two distinct routes', rows22, zips22)
        # 1.0.7.22 needs routes: a found counterpart without them, through the tool and through build.py
        tool_case('routes: 1.0.7.22, a found counterpart without routes', lambda r: r['edits'][0]['counterpart'].pop('routes'),
                  r'Entry trampoline fx_hide: a counterpart found needs its routes', rows22, zips22)
        spec22n = {'stockBase': key22[1], 'stockAP': cfg22['newAP'], 'newOnly': block22,
                   'edits': [dict({k: x[k] for k in ('offset', 'address', 'before', 'pad')}, role=x['role'],
                                  kind='bw' if 'entry' in x else 'bl', target='fixture_hook') for x in block22['edits']]}
        linked22 = {x['symbol']: int(x['address'], 16) for x in block22['linkld']}
        build_case('1.0.7.22: the fixture', lambda s, l: None, None, new22.raw, linked22, spec22n)
        build_case('1.0.7.22: a found counterpart without routes',
                   lambda s, l: row(s, 'Entry trampoline fx_hide')['counterpart'].pop('routes'),
                   r'Entry trampoline fx_hide: a counterpart found needs its routes', new22.raw, linked22, spec22n)
        fw22 = minimal_tree(Path(tmp)/'b', old22, {'fx_edge': entry['edge'][0] | 1})
        pcfg = {'stringChanges': {}, 'reviewedEntries': cfg22['reviewedEntries']}
        probe_case('1.0.7.22 hide: the reviewed entry names its address', pcfg, (old22, new22), fw22, block22,
                   ('line', r'newOnly Entry trampoline fx_hide: its 1\.0\.6\.11 counterpart \S+ derives to %s' % hex(entry['new'])))
        probe_case('1.0.7.22: a link row whose symbol the old tree has', pcfg, (old22, new22), fw22, block22,
                   ('line', r'newOnly fx_edge: its 1\.0\.6\.11 counterpart \S+ derives to %s' % hex(entry['edge'][1] | 1)))
        probe_case('1.0.7.22 hide: the same, the entry disabled', pcfg, (old22, new22), fw22, block22,
                   ('refused', r'fx_hide: the counterpart \S+ derives to %s, not %s' % (hex(entry['wrong']), hex(entry['new']))),
                   disabled=frozenset({'reviewed-entry'}))

        # run(), derive-only: the old tree's own edit row at the entry's address resolves through it
        fw22b = minimal_tree(Path(tmp)/'c', old22, {'fx_edge': entry['edge'][0] | 1})
        spec22 = json.loads((fw22b/'build-inputs.json').read_text())
        spec22['edits'] = [{'role': 'Entry trampoline fx_hide', 'offset': hex(at22 - ind.FLASH), 'address': hex(at22), 'kind': 'bw',
                            'before': old22.raw[at22 - ind.FLASH:at22 - ind.FLASH + 4].hex(), 'pad': 0}]
        (fw22b/'build-inputs.json').write_text(json.dumps(spec22))
        for label, disabled, want in (('run(): the old tree\'s hide row resolves through the entry', frozenset(), entry['new']),
                                      ('run(): the same, the entry disabled', frozenset({'reviewed-entry'}), entry['wrong'])):
            got = ind.run(fw22b, fw22b, None, old22, new22, {**pcfg, 'knownBad': {}}, None, True, disabled)
            r = next(x for x in got[1] if x['name'] == 'Entry trampoline fx_hide')
            print('run          %-60s %s (%s)' % (label, hex(r['new']) if r['new'] is not None else None, '; '.join(r['problems']) or 'no problem'))
            if r['new'] != want or r['problems']:
                fails.append('run(): %s gave %s %s, not %s' % (label, r['new'], r['problems'], hex(want)))

        # reviewedEntries, case by case, on rows shaped as the derivation leaves the hide row
        edge = 'corroborates the short window: %s->%s' % (hex(entry['edge'][0]), hex(entry['edge'][1]))

        def entry_case(label, mutate_row, want, mutate_entry=None, disabled=frozenset(), no_row=False, new_img=None):
            r = {'kind': 'edit', 'name': 'Entry trampoline hide', 'old': at22, 'new': entry['wrong'], 'problems': [],
                 'methods': {'sig': 'fixture', 'edge': edge}, 'sigrep': {'note': 'backward windows only'}}
            mutate_row(r)
            before = copy.deepcopy(r)
            c = {'reviewedEntries': {at22: dict(entry)}}
            if mutate_entry:
                mutate_entry(c['reviewedEntries'][at22])
            lines_, fails_, applied = ind.reviewed_entries(c, [] if no_row else [r], None, old22, new_img or new22, disabled)
            got = ('fails' if fails_ else 'applied' if applied else 'problem' if r['problems'] != before['problems']
                   else 'unchanged' if r == before or set(r['methods']) - set(before['methods']) == {'reviewed-entry'} else 'other')
            print('reviewed     %-60s %s: %s' % (label, got, '; '.join(fails_ + lines_ + r['problems'])))
            if got != want or (want == 'applied' and (r['new'] != entry['new'] or r['problems'])) or \
                    (want == 'unchanged' and r['new'] != before['new']):
                fails.append('reviewedEntries: %s gave %s, not %s' % (label, got, want))

        entry_case('as the derivation leaves the row', lambda r: None, 'applied')
        entry_case('a forward window', lambda r: r['sigrep'].update(note=None), 'problem')
        entry_case('a caller vote', lambda r: r['methods'].update(call='1/1 votes for %s' % hex(entry['wrong'])), 'problem')
        entry_case('a T2 caller vote', lambda r: r['methods'].update(
            t2site='1 vote(s) from 1 caller site(s) that only T2 windows pair (%s: 1)' % hex(entry['wrong'])), 'problem')
        entry_case('t2site disabled (its placeholder is no vote)', lambda r: r['methods'].update(t2site='none (disabled)'), 'applied')
        entry_case('another edge', lambda r: r['methods'].update(edge=edge + ', ' + edge), 'problem')
        entry_case('an old caller list without one caller', lambda r: None, 'problem',
                   mutate_entry=lambda x: x.update(oldCallers=x['oldCallers'][:1]))
        entry_case('a new caller list with another site', lambda r: None, 'problem',
                   mutate_entry=lambda x: x.update(newCallers=(x['newCallers'][0], x['newCallers'][1] + 2)))
        # the first listed new caller turned, in memory, from a BL into a B.W to the same target (bit 14 of its second
        # halfword): the site list still matches, the instruction does not
        bw_raw = bytearray(new22.raw)
        at = entry['newCallers'][0] + 2 - ind.FLASH
        struct.pack_into('<H', bw_raw, at, struct.unpack_from('<H', bw_raw, at)[0] & ~0x4000)
        entry_case('a new caller that is a B.W to the entry', lambda r: None, 'problem', new_img=ind.Image(bytes(bw_raw), new22.name))
        entry_case('a row that derives elsewhere', lambda r: r.update(new=entry['wrong'] + 2), 'unchanged')
        entry_case('a row that already derives to the entry', lambda r: r.update(new=entry['new']), 'unchanged')
        entry_case('the entry disabled', lambda r: None, 'unchanged', disabled=frozenset({'reviewed-entry'}))
        entry_case('an entry at no edit row', lambda r: None, 'fails', no_row=True)

    # the table of the fixture's pair (1.0.5.12 to 1.0.6.11), not the active one: a newer committed table leaves 1.0.6.11
    table = rebase.load_table(FW/'baseline'/next(t[2] for t in rebase.TABLES if t[:2] == key))
    # the same table with retire lists, as rebase_derive writes them for a base that retires old-tree rows (1.0.7.22):
    # the fixture's found rows named there are carried rows, so none of them may say none
    retiring = copy.deepcopy(table)
    retiring['provenance']['reviewed']['universe'].update(
        retireLinkld={'fx_ctor': 'fixture', 'resume_fx_call': 'fixture'},
        retireEdits={'Entry trampoline fx_call': 'fixture', 'Fixture call site': 'fixture'})
    for label, tbl, mutate, want in (
            ('the fixture', table, lambda s: None, None),
            ('a newOnly symbol that the table has', table, lambda s: s['newOnly']['linkld'][0].update(symbol=table['linkld'][0]['symbol']), r'is a table symbol'),
            ('a newOnly edit role that the table has', table, lambda s: s['newOnly']['edits'][0].update(role=table['edits'][0]['role']), r'is a table role'),
            ('a newOnly block on the other base', table, lambda s: s['newOnly'].update(base=key[0]), r'newOnly is on'),
            ('retired rows carried, their counterparts found', retiring, lambda s: None, None),
            ('a retired edit re-declared none', retiring, lambda s: row(s, 'Entry trampoline fx_call').update(counterpart={'none': 'fixture'}),
             r'^newOnly row Entry trampoline fx_call is an old-tree row the table retires'),
            ('a retired link.ld row re-declared none', retiring, lambda s: row(s, 'fx_ctor').update(counterpart={'none': 'fixture'}),
             r'^newOnly row fx_ctor is an old-tree row the table retires'),
            ('a retired resume row re-declared none', retiring, lambda s: row(s, 'resume_fx_call').update(counterpart={'none': 'fixture'}),
             r'^newOnly row resume_fx_call is an old-tree row the table retires')):
        s = copy.deepcopy(spec)
        mutate(s)
        got = rebase.new_only(s, tbl, key[1])[2]
        print('rebase_apply %-60s %s' % (label, 'holds' if not got else 'problem: ' + '; '.join(got)))
        if (want is None) != (not got) or (want and not any(re.search(want, g) for g in got)):
            fails.append('rebase_apply: %s gave %r' % (label, got))
    with tempfile.TemporaryDirectory(prefix='new-only-') as tmp:
        tree_dir = Path(tmp)/'firmware'
        shutil.copytree(FW, tree_dir, ignore=shutil.ignore_patterns('build', '__pycache__'))
        path = tree_dir/'build-inputs.json'
        bi = json.loads(path.read_text())
        bi.pop('emuOverlay', None)   # so the refusal can only come from newOnly
        bi['newOnly'] = block
        path.write_text(json.dumps(bi, indent=2) + '\n')
        before = path.read_bytes()
        try:
            rebase.write(tree_dir, table, key[0])
            fails.append('rebase_apply: --write of a newOnly tree did not refuse')
        except SystemExit as x:
            print('rebase_apply %-60s refused: %s' % ('--write of a newOnly tree', x))
            if 'newOnly' not in str(x):
                fails.append('rebase_apply: --write was refused for another reason: %s' % x)
        if path.read_bytes() != before:
            fails.append('rebase_apply: a refused --write changed build-inputs.json')
    # the tree's own block, on the tree's base, without a build
    own = 'the tree has no newOnly block'
    if 'newOnly' in tree:
        base = tree['stockBase']
        cfg_own = next(c for k, c in ind.PAIRS.items() if k[1] == base)
        zip_own = ind.new_stock_path(cfg_own)
        n_own = build.check_new_only(tree, ind.load_ap(zip_own, cfg_own['newAP']))
        print('tree         %-60s holds (%d rows)' % ('build.py check_new_only of the tree\'s own block', n_own))
        entry_row = next(r for r in tree['newOnly']['edits'] if 'entry' in r)
        site_row = next(r for r in tree['newOnly']['edits'] if 'context' in r)
        with tempfile.TemporaryDirectory(prefix='new-only-own-') as tmp:
            own_dir = Path(tmp)/'firmware'
            shutil.copytree(FW, own_dir, ignore=shutil.ignore_patterns('build', '__pycache__'))
            own_table = rebase.load_table(fw=own_dir)
            path = own_dir/'build-inputs.json'

            def own_case(label, mutate, want):
                s = copy.deepcopy(tree)
                mutate(s)
                path.write_text(json.dumps(s, indent=2) + '\n')
                got = rebase.problems(own_dir, own_table, base)
                got = got or rebase.check_stock(own_dir, own_table, zip_own)
                print('rebase_apply %-60s %s' % (label, 'holds' if not got else 'problem: ' + '; '.join(got)))
                if (want is None) != (not got) or (want and not any(re.search(want, g) for g in got)):
                    fails.append('rebase_apply: the tree\'s own block, %s, gave %r' % (label, got))
            own_case("the tree's own block (--check, --check --stock)", lambda s: None, None)
            own_case("its edit %s with kind bl" % entry_row['role'],
                     lambda s: next(x for x in s['edits'] if x['role'] == entry_row['role']).update(kind='bl'),
                     r"newOnly edit '%s' does not match its edit" % re.escape(entry_row['role']))
            def flip(s, role, key, k):
                r = next(x for x in s['newOnly']['edits'] if x['role'] == role)
                raw = bytearray.fromhex(r[key] if k is None else r[key][k])
                raw[-1] ^= 1
                if k is None:
                    r[key] = raw.hex()
                else:
                    r[key][k] = raw.hex()
            own_case("one byte of %s's pin" % entry_row['role'], lambda s: flip(s, entry_row['role'], 'bytes', None),
                     r"newOnly edit '%s' pin and before bytes" % re.escape(entry_row['role']))
            own_case("one byte of %s's context after" % site_row['role'], lambda s: flip(s, site_row['role'], 'context', 1),
                     r"newOnly edit '%s' context and before bytes" % re.escape(site_row['role']))
            own_row = lambda s, role: next(x for x in s['newOnly']['edits'] if x['role'] == role)
            def own_kind_case(label, mutate, want):
                # a row with neither or both of entry and context: --check (problems) and --check --stock (check_stock)
                # are run separately, and each must report it (A1-2)
                s = copy.deepcopy(tree)
                mutate(s)
                path.write_text(json.dumps(s, indent=2) + '\n')
                for mode, got in (('--check', rebase.problems(own_dir, own_table, base)),
                                  ('--check --stock', rebase.check_stock(own_dir, own_table, zip_own))):
                    print('rebase_apply %-60s %s' % ('%s (%s)' % (label, mode), 'holds' if not got else 'problem: ' + '; '.join(got)))
                    if not any(re.search(want, g) for g in got):
                        fails.append('rebase_apply %s: the tree\'s own block, %s, gave %r' % (mode, label, got))
            own_kind_case("%s with neither entry nor context" % entry_row['role'], lambda s: own_row(s, entry_row['role']).pop('entry'),
                          r"newOnly edit '%s' has neither entry nor context" % re.escape(entry_row['role']))
            own_kind_case("%s with both entry and context" % entry_row['role'],
                          lambda s: own_row(s, entry_row['role']).__setitem__('context', list(site_row['context'])),
                          r"newOnly edit '%s' has both entry and context" % re.escape(entry_row['role']))
            own_case("%s's pin cut to its before" % entry_row['role'],
                     lambda s: own_row(s, entry_row['role']).update(bytes=entry_row['before']),
                     r"newOnly edit '%s' pin holds 4 bytes, not at least %d" % (re.escape(entry_row['role']), build.NEW_ONLY_PIN))
            own_case("%s's context after emptied" % site_row['role'],
                     lambda s: own_row(s, site_row['role'])['context'].__setitem__(1, ''),
                     r"newOnly edit '%s' context after holds 0 bytes, not at least %d" % (re.escape(site_row['role']), build.NEW_ONLY_PIN))
        own = ("the tree's own block (%d rows) holds under build.py and rebase_apply, which refuse a flipped kind, a pin byte, "
               "a context byte, a row with neither and one with both of entry and context (each through --check and --check "
               "--stock), a pin cut to its before and an empty context" % n_own)
    if fails:
        print('FAIL\n  ' + '\n  '.join(fails))
        return 1
    print('newOnly PASS: the fixture (%d link.ld rows, %d edits of which %d entry trampolines, pins from the stock images) '
          'holds; build.py, the block tool, the independent pin check, its probe and reviewed entries, and rebase_apply '
          'refuse each mutation by the check named for it; %d displaced-byte encodings judged alike by both decoders; %d '
          'entry trampolines of this tree position independent; --write refuses, and a tree without newOnly reads nothing; %s' % (
              len(block['linkld']), len(block['edits']), sum('entry' in x for x in block['edits']), len(REFUSED) + len(ALLOWED), n_tramp, own))
    return 0


if __name__ == '__main__':
    sys.exit(main())
