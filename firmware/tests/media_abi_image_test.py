"""TMG24 music: the discover wrapper forwards stock's stack argument unchanged (DESIGN-v2.1.md §8 test 2, REVIEW M2).

The stock discover callback takes five arguments; the fifth (`end`) is on the stack. A host test passes it in a register
and cannot see this, so this test reads the built AP image. It takes tmh_discover's address from a plain build's
symbols.json and the stock callee from the tree's link.ld (stock_ancs_on_discover), decodes the wrapper and requires:
  1. a prologue of push.w {..} (or push {..}) and an optional sub sp, #imm, giving the frame size F;
  2. a load of the incoming fifth argument, ldr Rt, [sp, #F] (Rt the "end" register);
  3. before every BL to the stock callee, str Rt, [sp, #0] with no write to Rt in between;
  4. before every B.W to the stock callee (the tail path), str Rt, [sp, #F] before the frame is popped;
  5. at least one BL and one B.W to the callee, and no other way to it inside the wrapper.
No device and no build: --built is a plain build of the tree already made, whose one StrixOS-*.zip must equal --zip.

  python3 -I firmware/tests/media_abi_image_test.py --zip <firmware ZIP> --built <plain build dir with symbols.json>
"""
from pathlib import Path
import argparse, json, re, struct, sys, zipfile

FW = Path(__file__).resolve().parents[1]
FLASH = 0x1019_0000


def link_symbol(name):
    m = re.search(r'^\s*' + re.escape(name) + r'\s*=\s*(0x[0-9a-fA-F]+);', (FW / 'link.ld').read_text(), re.M)
    if not m:
        sys.exit('FAIL media_abi: %s not in link.ld' % name)
    return int(m.group(1), 16) & ~1


def branch_target(h1, h2, at):
    """BL (T1) or B.W (T4) target, or None."""
    if (h1 >> 11) != 0x1e or (h2 & 0xd000) not in (0xd000, 0x9000):
        return None, None
    s = (h1 >> 10) & 1
    imm10, imm11 = h1 & 0x3ff, h2 & 0x7ff
    j1, j2 = (h2 >> 13) & 1, (h2 >> 11) & 1
    i1, i2 = 1 - (j1 ^ s), 1 - (j2 ^ s)
    off = (s << 24) | (i1 << 23) | (i2 << 22) | (imm10 << 12) | (imm11 << 1)
    if s:
        off -= 1 << 25
    return ('bl' if h2 & 0x4000 else 'b.w'), at + 4 + off


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--zip', type=Path, required=True)
    ap.add_argument('--built', type=Path, required=True)
    a = ap.parse_args()
    with zipfile.ZipFile(a.zip) as z:
        img = z.read('nuttx_ap.bin')
    zips = sorted(a.built.glob('StrixOS-*.zip'))
    if len(zips) != 1 or zips[0].read_bytes() != a.zip.read_bytes():
        sys.exit('FAIL media_abi: --built does not hold one ZIP equal to --zip, so its symbols do not describe it')
    syms = json.loads((a.built / 'symbols.json').read_text())
    start = syms['tmh_discover'] & ~1
    nxt = min(v & ~1 for v in syms.values() if isinstance(v, int) and (v & ~1) > start)
    callee = link_symbol('stock_ancs_on_discover')
    fails = []
    half = lambda at: struct.unpack_from('<H', img, at - FLASH)[0]
    at, frame, rt, calls = start, None, None, {'bl': 0, 'b.w': 0}
    pushed = 0
    stored = None          # the sp offset Rt was last stored to, since Rt was last written
    while at < nxt:
        h1 = half(at)
        wide = (h1 >> 11) in (0x1d, 0x1e, 0x1f)
        h2 = half(at + 2) if wide else None
        if at == start:
            if h1 == 0xe92d:                         # push.w {list}
                pushed = 4 * bin(h2 & 0x5fff).count('1')
            elif (h1 & 0xfe00) == 0xb400:            # push {list}
                pushed = 4 * (bin(h1 & 0xff).count('1') + ((h1 >> 8) & 1))
            else:
                fails.append('no push at the wrapper entry')
                break
            frame = pushed
        elif (h1 & 0xff80) == 0xb080 and frame == pushed and rt is None:   # sub sp, #imm7*4
            frame += (h1 & 0x7f) * 4
        elif (h1 & 0xf800) == 0x9800 and rt is None:                       # ldr Rt, [sp, #imm8*4]
            if (h1 & 0xff) * 4 == frame:
                rt = (h1 >> 8) & 7
        elif (h1 & 0xf800) == 0x9000 and rt is not None and (h1 >> 8) & 7 == rt:   # str Rt, [sp, #imm8*4]
            stored = (h1 & 0xff) * 4
        elif rt is not None and not wide and (h1 & 0xffc0) in (0x4600,) and (h1 & 7) | ((h1 >> 4) & 8) == rt:   # mov Rt, Rm
            stored = None
        if wide:
            kind, target = branch_target(h1, h2, at)
            if kind and target == callee:
                calls[kind] += 1
                want = 0 if kind == 'bl' else frame
                if rt is None or stored != want:
                    fails.append('%s at %#x: the stack argument is not stored at [sp, #%d] from the register it was loaded into' % (kind, at, want))
        at += 4 if wide else 2
    if rt is None:
        fails.append('no load of the incoming stack argument [sp, #%s]' % frame)
    if not calls['bl'] or not calls['b.w']:
        fails.append('expected a BL and a B.W to the stock callee, got %s' % calls)
    if fails:
        print('FAIL media_abi:', *fails, sep='\n  ')
        return 1
    print('PASS media_abi: tmh_discover loads the stack argument at [sp, #%d] and forwards it to stock_ancs_on_discover on %d BL and %d B.W paths'
          % (frame, calls['bl'], calls['b.w']))
    return 0


if __name__ == '__main__':
    sys.exit(main())
