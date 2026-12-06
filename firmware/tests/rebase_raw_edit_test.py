#!/usr/bin/env python3
"""Mutation cases for the raw-edit rule of the two rebase tools (TMG23; firmware/tools/rebase_derive.py
raw_edit_check, tests/rebase_independent_test.py raw_edit_site). Offline: reads the two stock AP images of the
1.0.5.12 to 1.0.6.11 pair (the second from $TURBO_INPUTS) at their pinned hashes.

The fixture is the pair's one addedRawEdits entry (old site, old before, callee name): ensureBoardView's BoardView
allocation. The callee's old value is the target of the old before's BL; its new value comes from the independent
test's masked signature; the new site and the new before come from the independent test's raw_edit_site. None of them
is read from the table or typed here. Each tool's check must:
  - pass the real site;
  - refuse a wrong callee (the old and new targets of the setState call site, another addedCallSites entry);
  - refuse an old before that differs from the old image, and one that does not end in a BL (its first instruction);
  - refuse a new image where the context before the site occurs zero times (a byte of it changed) or twice (copied
    elsewhere), and one where the context after the before occurs zero times;
  - refuse an old image where the context before the site occurs twice (only the old-image uniqueness check catches it);
  - refuse a new BL retargeted to another function, the context unchanged (the BL displacement is masked there, so only
    the new-side check catches it: the callee check in the independent tool, which reads the new before from the image;
    in derive, whose new before is the reviewed literal, the check that the image holds that literal);
  - derive only (the independent tool finds the new site itself): refuse a new site that is not the derived one.
Each refusal must name the check that refuses it (a regex per tool); where marked, that check alone. The images are
changed in memory only."""
import importlib.util
import re
import struct
import sys
from pathlib import Path

FW = Path(__file__).resolve().parents[1]


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    ind = load(FW/'tests/rebase_independent_test.py', 'raw_edit_independent')
    der = load(FW/'tools/rebase_derive.py', 'raw_edit_derive')
    key = ('1.0.5.12', '1.0.6.11')
    cfg = ind.PAIRS[key]
    old = ind.Image(ind.load_ap(ind.ROOT/cfg['oldStock'], cfg['oldAP']), key[0])
    new = ind.Image(ind.load_ap(ind.new_stock_path(cfg), cfg['newAP']), key[1])
    (role, (at, before, callee)), = cfg['addedRawEdits'].items()
    n = len(before) // 2
    d = ind.Deriver(old, new)
    bl_at = at + n - 4
    b = ind.branch(old, bl_at)
    assert b and b[0] == 'bl', 'the fixture before does not end in a BL'
    callee_old = b[1] | 1
    callee_new = d.sig(callee_old & ~1)[0]
    assert callee_new is not None, 'the callee does not derive'
    callee_new |= 1
    nat, nb, why = ind.raw_edit_site(old, new, at, before, callee_old, callee_new)
    assert not why and nat is not None, 'the fixture does not hold: %s' % '; '.join(why)
    cs_at, cs_before, _ = cfg['addedCallSites']['Call site vm_set_state']
    wb = ind.branch(old, cs_at)
    wrong_old = wb[1] | 1
    wrong_new = d.sig(wrong_old & ~1)[0] | 1
    print('fixture: %s old %s (%s, callee %s) -> new %s (%s, callee %s)' % (role, hex(at), before, hex(callee_old), hex(nat), nb,
                                                                           hex(callee_new)))
    nb_bytes = bytes.fromhex(nb)

    def changed(img, edits):
        raw = bytearray(img.raw)
        for va, data in edits:
            raw[va - ind.FLASH:va - ind.FLASH + len(data)] = data
        return bytes(raw)

    def bl(pc, target):
        """A T4 BL at pc to target (written here from the ARM ARM, checked by the independent tool's decoder)."""
        off = target - (pc + 4)
        assert -(1 << 24) <= off < (1 << 24) and not off & 1
        s = 1 if off < 0 else 0
        i1, i2 = (off >> 23) & 1, (off >> 22) & 1
        j1, j2 = (1 - i1) ^ s, (1 - i2) ^ s
        return struct.pack('<HH', 0xf000 | s << 10 | (off >> 12) & 0x3ff, 0xd000 | j1 << 13 | j2 << 11 | (off >> 1) & 0x7ff)

    ctx = ind.RAW_EDIT_CONTEXT
    assert ctx == der.RAW_EDIT_CONTEXT, 'the two tools use different context lengths'
    # a byte the T1 mask keeps in each context: the last halfword before the site (strb.w r5,[r0,#0x1cc] high half) and
    # the first instruction after the new before (mov r6,r0); both are checked to be neither a branch nor a pool load
    flip_before, flip_after = nat - 2, nat + len(nb_bytes)
    assert not ind.branch(new, nat - 4) and not ind.literal_ref(new, nat - 4), 'the probe needs a plain instruction before the site'
    assert new.h(flip_after) >> 11 not in (0x1d, 0x1e, 0x1f) and not ind.literal_ref(new, flip_after), 'the probe needs a 16-bit plain instruction after the new before'
    window = new.raw[nat - ctx - ind.FLASH:nat - ind.FLASH]
    old_window = old.raw[at - ctx - ind.FLASH:at - ind.FLASH]
    retarget = bl(nat + len(nb_bytes) - 4, wrong_new & ~1)
    first = before[:4] if old.h(at) >> 11 not in (0x1d, 0x1e, 0x1f) else before[:8]
    # (label, mutation, derive expectation, independent expectation); an expectation is None (holds), 'skip', or
    # (regex, alone)
    cases = [
        ('the real site', dict(), None, None),
        ('a wrong callee', dict(callee=(wrong_old, wrong_new)),
         (r'^the old before at \S+: the BL goes to \S+, not to the callee', False),
         (r'^the old before at \S+ is not whole instructions ending in a BL to', False)),
        ('an old before that differs from the old image', dict(before='%x' % (int(before, 16) ^ 1 << 8 * (n - 1))),
         (r'^the old image holds \w+ at \S+, not the before', False), (r'^the old image does not hold', False)),
        ('an old before that does not end in a BL', dict(before=first),
         (r'^the old before at \S+: not whole instructions ending in their only BL', False),
         (r'^the old before at \S+ is not whole instructions ending in a BL', False)),
        ('a context before that occurs zero times in the new image', dict(new=[(flip_before, bytes([new.raw[flip_before - ind.FLASH] ^ 0x01]))]),
         (r'context before of \S+ occurs 1 times in the old image \(\S+\) and 0 times in the new', True),
         (r'masked context before \S+ occurs 1 times in the old image and 0 in the new', True)),
        ('a context before that occurs twice in the new image', dict(new=[(nat - ctx + 0x40000, window)]),
         (r'context before of \S+ occurs 1 times in the old image \(\S+\) and 2 times in the new', True),
         (r'masked context before \S+ occurs 1 times in the old image and 2 in the new', True)),
        ('a context after that occurs zero times in the new image', dict(new=[(flip_after, bytes([new.raw[flip_after - ind.FLASH] ^ 0x01]))]),
         (r'context after of \S+ occurs 1 times in the old image \(\S+\) and 0 times in the new', True),
         (r'masked context after \S+ occurs 1 times in the old image and 0 in the new', True)),
        ('a context before that occurs twice in the old image', dict(old=[(at - ctx + 0x40000, old_window)]),
         (r'context before of \S+ occurs 2 times in the old image', True),
         (r'masked context before \S+ occurs 2 times in the old image', True)),
        ('a new BL to another function, context unchanged', dict(new=[(nat + len(nb_bytes) - 4, retarget)]),
         (r'^the new image holds \w+ at \S+, not the reviewed before change', True),
         (r'are not whole instructions ending in their only BL/B.W, a BL to the callee', True)),
        ('a new site that is not the derived one', dict(nat=nat + 2),
         (r'not once at \S+ and once at', False), 'skip'),
    ]
    fails = []
    for label, m, want_der, want_ind in cases:
        c_old, c_new = m.get('callee', (callee_old, callee_new))
        o_before = m.get('before', before)
        img = ind.Image(changed(new, m['new']), key[1]) if 'new' in m else new
        oimg = ind.Image(changed(old, m['old']), key[0]) if 'old' in m else old
        n_at = m.get('nat', nat)
        got = {}
        got['derive'] = der.raw_edit_check(der.Methods(oimg.raw, img.raw, {}), at, n_at, bytes.fromhex(o_before), nb_bytes, c_old, c_new)
        if want_ind != 'skip':
            got['independent'] = ind.raw_edit_site(oimg, img, at, o_before, c_old, c_new)[2]
        for tool, want in (('derive', want_der), ('independent', want_ind)):
            if want == 'skip':
                continue
            g = got[tool]
            print('%-12s %-58s %s' % (tool, label, 'holds' if not g else 'refused: ' + '; '.join(g)))
            if want is None:
                if g:
                    fails.append('%s: %s was refused' % (tool, label))
                continue
            named = [r for r in g if re.search(want[0], r)]
            if not named:
                fails.append('%s: %s was %s, not by the check matching %r' % (tool, label, 'refused' if g else 'not refused', want[0]))
            elif want[1] and len(g) != 1:
                fails.append('%s: %s was refused by %d checks, expected the named one alone' % (tool, label, len(g)))
    if fails:
        print('FAIL\n  ' + '\n  '.join(fails))
        return 1
    print('rebase raw-edit rule PASS: both tools hold the real site and refuse each of %d mutations by the check named for it'
          % (len(cases) - 1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
