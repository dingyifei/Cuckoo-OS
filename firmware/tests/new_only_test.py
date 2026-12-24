#!/usr/bin/env python3
"""Mutation cases for build-inputs.json newOnly, the base-only stock rows (rows with no counterpart on the
older base, or with one that the rebase rules cannot vouch for): build.py check_new_only, check_counterpart and its routes, displaced_pi and check_trampolines (and build()'s call of it),
tools/new_only_block.py, and tools/rebase_apply.py new_only and --write. Offline: reads the stock AP images of 1.0.5.12,
1.0.6.11 and 1.0.7.22 (all but the 1.0.5.12 one from $TURBO_INPUTS), each at its pinned hash.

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
  - position independence: each refused instruction class through build.py displaced_pi, and the allowed ones; a
    stored pointer counts at an aligned offset only; every table trampoline of this tree passes
    check_trampolines; one whose displaced bytes read the PC is refused by it, and by build() before build() makes its
    output folder or compiles (the tree-state checks before it are stubbed, so the case does not depend on the tree);
  - tools/new_only_block.py: an entry trampoline whose bytes read the PC, one without its resume row, an entry proof
    that does not hold, and a found counterpart with one route, or none, on a base that needs routes (1.0.7.22);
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
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import struct
import sys
import tempfile
import zipfile

FW = Path(__file__).resolve().parents[1]
CTOR, CTOR_OLD = 0x106a_ca51, 0x1068_cda5          # BoardView constructor, and its 1.0.5.12 counterpart
SETTER = 0x1062_0c27                                # backlight setter wrapper (level, trigger); none on 1.0.5.12
SITE, SITE_OLD = 0x106a_2ef8, 0x1068_4bda          # ensureBoardView's call of the constructor
TWIN = 0x105a_cb11                                  # the zh language test, which has an identical-code twin
KEEP, KEEP_OLD = 0x1061_ccf0, 0x1062_5ef0          # the gauge keep-alive entry (one BL caller), and its 1.0.5.12 one
RESET = 0x105a_a8e8                                 # the reset worker's timer callback (a stored pointer only)
LDR_FIRST = 0x1042_d2b0                             # a called function whose first instruction is an LDR literal
MESSAGE = 0x105b_b510                               # the remote message handler: no BL caller, one pointer, in .data
HIDE, HIDE_OLD = 0x1071_0c12, 0x106a_5234          # 1.0.7.22: the menu hide entry, and its 1.0.6.11 counterpart
EDGE, EDGE_OLD = 0x1077_0861, 0x106f_16c9          # 1.0.7.22: a function it calls, and its counterpart
ROUTES = ['fixture route one (m, this test)', 'fixture route two (c, this test)']
# Thumb encodings written here (not image bytes): 4 displaced bytes each, refused with the class named, or allowed
REFUSED = {'ldr literal': '014b00bf', 'adr': '02a000bf', 'add rd, pc': '784400bf', 'mov rd, pc': '784600bf',
           'bx lr': '704700bf', 'b': '00e000bf', 'b<c>': '00d000bf', 'cbz': '00b100bf', 'it': '08bf00bf',
           'pop {pc}': '10bd00bf', 'bl': 'fff7feff', 'b.w': 'fff7febf', 'b<c>.w': '00f00080', 'ldr.w literal': 'dff80800',
           'ldrd literal': 'dfe90201', 'vldr literal': '9fed020a', 'adr.w (addw)': '0ff20800', 'adr.w (subw)': 'aff20800',
           'tbb': 'd0e801f0', 'ldr.w pc': 'd0f800f0', 'pop.w {pc}': 'bde81080', 'split 32-bit': 'b0b52de9', 'odd': 'b0b500',
           # The other forms of the same classes: each opcode bit that a class leaves open, and the second halfword of the four bytes.
           'cbz +64': '00b300bf', 'cbnz': '00b900bf', 'cbnz +64': '00bb00bf', 'cbnz second': '00bf00b9', 'b<c> last condition': '00dd00bf',
           'blx r0': '804700bf', 'cmp r0, pc': '784500bf', 'add pc, r0': '874400bf', 'mov pc, r0': '874600bf', 'tbh': 'd0e811f0',
           'ldrb.w literal': '9ff80810', 'ldrh.w literal, back': '3ff80810', 'ldm {pc}': 'b0e80180', 'ldmdb {pc}': '30e90180'}
ALLOWED = {'push; mov': '10b50446', 'push.w': '2de93040', 'mov.w #imm': '4ff00100', 'mrs': 'eff31080',
           'ldr imm5': '486800bf', 'nop; nop': '00bf00bf', 'sub sp': '82b000bf', 'pld': '90f800f0'}


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def stock_ap(build, rebase, base):
    """(stock ZIP path, nuttx_ap.bin) of a base, the image at the hash the rebase tables pin."""
    path = build.stock_zip_path(base)
    with zipfile.ZipFile(path) as z:
        raw = z.read('nuttx_ap.bin')
    want = next(x['bases'][base]['stockAP'] for x in reversed(rebase.table_chain()) if base in x['bases'])
    if hashlib.sha256(raw).hexdigest() != want:
        raise SystemExit('%s: nuttx_ap.bin is not the pinned one of %s' % (path, base))
    return path, raw, want


def main():
    build = load(FW/'build.py', 'new_only_build')
    rebase = load(FW/'tools/rebase_apply.py', 'new_only_rebase')
    tool = load(FW/'tools/new_only_block.py', 'new_only_tool')
    key = ('1.0.5.12', '1.0.6.11')
    old_zip = stock_ap(build, rebase, key[0])[0]
    new_zip, ap, ap_sha = stock_ap(build, rebase, key[1])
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
    spec = {'stockBase': key[1], 'stockAP': ap_sha, 'edits': edits, 'newOnly': block}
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

    # position independence
    for label, text, want in [(k, v, True) for k, v in REFUSED.items()] + [(k, v, False) for k, v in ALLOWED.items()]:
        raw = bytes.fromhex(text)
        got = build.displaced_pi(raw)
        print('pi           %-60s %s' % (label, got))
        if bool(got) != want:
            fails.append('position independence: %s should be %s' % (label, 'refused' if want else 'allowed'))
    word = struct.pack('<I', 0x1019_1001)
    for label, raw, want in (('a pointer word at an aligned offset', bytes(4) + word + bytes(2), True),
                             ('the same word at an unaligned offset only', bytes(2) + word + bytes(4), False)):
        got = build.entry_proof(raw, 0x1019_1000, 'pointer')
        print('proof        %-60s %s' % (label, got))
        if got != want:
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
    stubs = {'load_spec': lambda: copy.deepcopy(bad), 'rebase_state': lambda root=None: build.stock_base(bad),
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

    # 1.0.7.22, which needs routes: the menu hide entry and its edge callee
    zip22, ap22, ap22_sha = stock_ap(build, rebase, '1.0.7.22')
    zips22 = (zip22, new_zip)
    rows22 = {'note': 'fixture', 'linkld': [{'symbol': 'resume_fx_hide', 'address': hex(HIDE + 5), 'what': 'fixture',
                                             'counterpart': {'old': hex(HIDE_OLD + 5), 'refusedBy': 'fixture'}},
                                            {'symbol': 'fx_edge', 'address': hex(EDGE), 'what': 'the edge callee',
                                             'counterpart': {'old': hex(EDGE_OLD), 'refusedBy': 'fixture', 'routes': ROUTES}}],
              'edits': [{'role': 'Entry trampoline fx_hide', 'address': hex(HIDE), 'entry': 'call',
                         'counterpart': {'old': hex(HIDE_OLD), 'refusedBy': 'fixture', 'routes': ROUTES}}]}
    block22 = tool.block(rows22, *zips22)
    tool_case('routes: one route on a base that needs routes',
              lambda r: r['edits'][0]['counterpart'].update(routes=ROUTES[:1]), r'at least two distinct routes', rows22, zips22)
    # 1.0.7.22 needs routes: a found counterpart without them, through the tool and through build.py
    tool_case('routes: 1.0.7.22, a found counterpart without routes', lambda r: r['edits'][0]['counterpart'].pop('routes'),
              r'Entry trampoline fx_hide: a counterpart found needs its routes', rows22, zips22)
    spec22n = {'stockBase': '1.0.7.22', 'stockAP': ap22_sha, 'newOnly': block22,
               'edits': [dict({k: x[k] for k in ('offset', 'address', 'before', 'pad')}, role=x['role'],
                              kind='bw' if 'entry' in x else 'bl', target='fixture_hook') for x in block22['edits']]}
    linked22 = {x['symbol']: int(x['address'], 16) for x in block22['linkld']}
    build_case('1.0.7.22: the fixture', lambda s, l: None, None, ap22, linked22, spec22n)
    build_case('1.0.7.22: a found counterpart without routes',
               lambda s, l: row(s, 'Entry trampoline fx_hide')['counterpart'].pop('routes'),
               r'Entry trampoline fx_hide: a counterpart found needs its routes', ap22, linked22, spec22n)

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
        zip_own, ap_own, _ = stock_ap(build, rebase, base)
        n_own = build.check_new_only(tree, ap_own)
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
          'holds; build.py, the block tool and rebase_apply '
          'refuse each mutation by the check named for it; %d displaced-byte encodings judged as written; %d '
          'entry trampolines of this tree position independent; --write refuses, and a tree without newOnly reads nothing; %s' % (
              len(block['linkld']), len(block['edits']), sum('entry' in x for x in block['edits']), len(REFUSED) + len(ALLOWED), n_tramp, own))
    return 0


if __name__ == '__main__':
    sys.exit(main())
