#!/usr/bin/env python3
"""Mutation cases for the call-site rule of the two rebase tools (TMG20; firmware/tools/rebase_derive.py
call_site_check, tests/rebase_independent_test.py call_site_check). Offline: reads the two stock AP images of the
1.0.5.12 to 1.0.6.11 pair (the second from $TURBO_INPUTS) at their pinned hashes.

The fixture is the pair's callSiteProbe: the opcode-1 Batt Report call (old site, old before, callee old value, and a
wrong callee). The new site and the callee's new value are derived here by the independent test's own pairing (site
windows and the masked signature), never read from the table. Each tool's check must:
  - pass the real site;
  - refuse a wrong callee (another reviewed code symbol's old and new values);
  - refuse a site whose old bytes are not a BL (the instruction before it), and a before that differs from the image;
  - refuse a new image where the site's masked window occurs zero times (a byte of the window changed) or twice (the
    window copied elsewhere);
  - refuse a new site that is not the derived one (the next instruction);
  - refuse a new BL retargeted to another function with the window unchanged (only the new-side callee check catches it);
  - refuse an old image where the site's window occurs twice (only the old-image uniqueness check catches it).
Each refusal must name the check that refuses it (a regex per tool), and the two cases above must be refused by that
check alone, so removing it would let them through. It also checks that the site is an instruction start in both
images: a linear Thumb decode from every even address 16 to 512 bytes before it lands on it.
The images are changed in memory only."""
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
    ind = load(FW/'tests/rebase_independent_test.py', 'call_site_independent')
    der = load(FW/'tools/rebase_derive.py', 'call_site_derive')
    key = ('1.0.5.12', '1.0.6.11')
    cfg = ind.PAIRS[key]
    old = ind.Image(ind.load_ap(ind.ROOT/cfg['oldStock'], cfg['oldAP']), key[0])
    new = ind.Image(ind.load_ap(ind.new_stock_path(cfg), cfg['newAP']), key[1])
    at, before, callee_old, wrong_old = cfg['callSiteProbe']
    d = ind.Deriver(old, new)
    nat = d.site(at)
    callee_new = d.sig(callee_old & ~1)[0]
    wrong_new = d.sig(wrong_old & ~1)[0]
    assert nat is not None and callee_new is not None and wrong_new is not None, 'the probe does not derive'
    callee_new |= callee_old & 1
    wrong_new |= wrong_old & 1
    print('probe: old site %s -> %s, callee %s -> %s' % (hex(at), hex(nat), hex(callee_old), hex(callee_new)))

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
        h1 = 0xf000 | s << 10 | (off >> 12) & 0x3ff
        h2 = 0xd000 | j1 << 13 | j2 << 11 | (off >> 1) & 0x7ff
        return struct.pack('<HH', h1, h2)

    # The site is an instruction start in both images: a linear decode from any even address 16 to 512 bytes back
    # (32-bit when the first halfword's top five bits are 0b11101, 0b11110 or 0b11111) lands on it.
    for img, site in ((old, at), (new, nat)):
        missed = []
        for back in range(16, 514, 2):
            pc = site - back
            while pc < site:
                pc += 4 if img.h(pc) >> 11 in (0x1d, 0x1e, 0x1f) else 2
            if pc != site:
                missed.append(back)
        assert not missed, 'a linear decode from %d of 249 start points before %s steps over it' % (len(missed), hex(site))
    print('instruction start: a linear decode from each of 249 start points 16..512 bytes back lands on %s (old) and %s (new)' % (hex(at), hex(nat)))

    # the instruction before the site: whole and not a BL (checked here, so the case keeps meaning something)
    prev = at - 4
    assert ind.branch(old, prev) is None and not ind.branch(old, at - 2), 'the probe needs a non-BL 4 bytes before the site'
    prev_before = old.raw[prev - ind.FLASH:prev - ind.FLASH + 4].hex()
    # The two tools use different windows (independent CALL_SITE_WINDOW, derive SITE_BYTES forward), so the changes
    # cover both: zero: one unmasked byte inside both (the 16-bit instruction after the BL); twice: the union of both
    # windows copied over code far away.
    lo, hi = min(ind.CALL_SITE_WINDOW[0], 0), max(ind.CALL_SITE_WINDOW[1], der.SITE_BYTES)
    after = nat + 4
    assert not ind.branch(new, after) and new.h(after) >> 11 not in (0x1d, 0x1e, 0x1f), 'the probe needs a 16-bit instruction after the BL'
    flip = bytes([new.raw[after - ind.FLASH] ^ 0x40])
    window = new.raw[nat + lo - ind.FLASH:nat + hi - ind.FLASH]
    elsewhere = nat + lo + 0x40000
    old_window = old.raw[at + lo - ind.FLASH:at + hi - ind.FLASH]
    old_elsewhere = at + lo + 0x40000
    retarget = bl(nat, wrong_new & ~1)
    rb = ind.branch(ind.Image(changed(new, [(nat, retarget)]), key[1]), nat)
    assert rb and rb[0] == 'bl' and rb[1] == wrong_new & ~1, 'the retargeted BL does not decode to the wrong callee: %r' % (rb,)
    # (label, mutation, expected: None = holds; else (derive regex, independent regex, alone)). alone: that reason must
    # be the only one, so the check named is the one that refuses the case.
    cases = [
        ('the real site', dict(), None),
        ('a wrong callee', dict(callee=(wrong_old, wrong_new)), (r'^the old before at \S+ is a BL to \S+, not to the callee', r'^the old BL at \S+ goes to \S+, not to the callee', False)),
        ('old bytes that are not a BL', dict(site=(prev, prev_before)), (r'^the old before at \S+ \(\w+\) is not a BL', r'^the old site \S+ is not a BL', False)),
        ('a before that differs from the old image', dict(before='%08x' % (int(before, 16) ^ 1)), (r'^the old image holds \w+ at \S+, not the before', r'^the old image does not hold', False)),
        ('a window that occurs zero times in the new image', dict(new=[(after, flip)]), (r'occurs 0 times in the new image', r'occurs 0 times in the new image', False)),
        ('a window that occurs twice in the new image', dict(new=[(elsewhere, window)]), (r'occurs 2 times in the new image', r'occurs 2 times in the new image', False)),
        ('a new site that is not the derived one', dict(nat=nat + 4), (r'occurs 1 times in the new image \(\S+\), not once at', r'occurs 1 times in the new image \(\S+\), not once at', False)),
        ('a new BL to another function, window unchanged', dict(new=[(nat, retarget)]), (r'^the new bytes at \S+ is a BL to \S+, not to the callee', r'^the new BL at \S+ goes to \S+, not to the callee', True)),
        ('a window that occurs twice in the old image', dict(old=[(old_elsewhere, old_window)]), (r'occurs 2 times in the old image', r'occurs 2 times in the old image', True)),
    ]
    assert len(window) == hi - lo >= 16 and len(old_window) == hi - lo
    fails = []
    for label, m, ok in cases:
        o_at, o_before = m.get('site', (at, before))
        c_old, c_new = m.get('callee', (callee_old, callee_new))
        o_before = m.get('before', o_before)
        img = ind.Image(changed(new, m['new']), key[1]) if 'new' in m else new
        oimg = ind.Image(changed(old, m['old']), key[0]) if 'old' in m else old
        n_at = m.get('nat', nat)
        got_ind = ind.call_site_check(oimg, img, o_at, n_at, o_before, c_old, c_new)
        got_der = der.call_site_check(oimg.raw, img.raw, o_at, n_at, bytes.fromhex(o_before), c_old, c_new)
        for tool, got, want in (('independent', got_ind, ok and ok[1]), ('derive', got_der, ok and ok[0])):
            print('%-12s %-50s %s' % (tool, label, 'holds' if not got else 'refused: ' + '; '.join(got)))
            if ok is None:
                if got:
                    fails.append('%s: %s was refused' % (tool, label))
                continue
            named = [r for r in got if re.search(want, r)]
            if not named:
                fails.append('%s: %s was %s, not by the check matching %r' % (tool, label, 'refused' if got else 'not refused', want))
            elif ok[2] and len(got) != 1:
                fails.append('%s: %s was refused by %d checks, expected the named one alone' % (tool, label, len(got)))
    if fails:
        print('FAIL\n  ' + '\n  '.join(fails))
        return 1
    print('rebase call-site rule PASS: the site is an instruction start in both images; both tools hold the real site and refuse each of %d mutations by the check named for it (the new-side callee and old-image uniqueness checks alone)' % (len(cases) - 1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
