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
  - refuse a new site that is not the derived one (the next instruction).
The images are changed in memory only."""
import importlib.util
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
    cases = [
        ('the real site', dict(), True),
        ('a wrong callee', dict(callee=(wrong_old, wrong_new)), False),
        ('old bytes that are not a BL', dict(site=(prev, prev_before)), False),
        ('a before that differs from the old image', dict(before='%08x' % (int(before, 16) ^ 1)), False),
        ('a window that occurs zero times in the new image', dict(new=[(after, flip)]), False),
        ('a window that occurs twice in the new image', dict(new=[(elsewhere, window)]), False),
        ('a new site that is not the derived one', dict(nat=nat + 4), False),
    ]
    assert len(window) == hi - lo >= 16
    fails = []
    for label, m, ok in cases:
        o_at, o_before = m.get('site', (at, before))
        c_old, c_new = m.get('callee', (callee_old, callee_new))
        o_before = m.get('before', o_before)
        img = ind.Image(changed(new, m['new']), key[1]) if 'new' in m else new
        n_at = m.get('nat', nat)
        got_ind = ind.call_site_check(old, img, o_at, n_at, o_before, c_old, c_new)
        got_der = der.call_site_check(old.raw, img.raw, o_at, n_at, bytes.fromhex(o_before), c_old, c_new)
        for tool, got in (('independent', got_ind), ('derive', got_der)):
            print('%-12s %-50s %s' % (tool, label, 'holds' if not got else 'refused: ' + '; '.join(got)))
            if (not got) != ok:
                fails.append('%s: %s %s' % (tool, label, 'was refused' if ok else 'was not refused'))
    if fails:
        print('FAIL\n  ' + '\n  '.join(fails))
        return 1
    print('rebase call-site rule PASS: both tools hold the real site and refuse each of %d mutations' % (len(cases) - 1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
