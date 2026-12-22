"""The 1.0.7.22 head-motion build block against the module's state homes, and the lock's head-motion switch.

1. build-inputs.json's bth block on a 1.0.7.22 tree: its two raw edits are the literals that make the state homes in
   bth-v1/bth_state.h (TD_STOCK_10722) safe. The .bss clear-end literal moves from the old stock end to the enable
   8-byte pad's end, which is trace ring A's start, so stock's reset clear zeroes the enable word and nothing past the
   pad.
   The heap-start literal moves from the old heap start (= the last-send time's address) to a 16-aligned address at or
   above the end of the previous sample. Every word the state uses is in one of the two windows.
2. build.py's bth_module_flags: a spec with a bth block adds nothing to the AP compile (lock_native.c's default,
   LOCK_MOTION 1), a spec without one adds -DTIO_BTH_MODULE=0, and the tree's own compile_flags follow its block.
3. With --stock-bth, the stock 1.0.7.22 nuttx_bth.bin: every edit's 'before' and every stock symbol's bytes are the stock
   bytes there, the old literals occur once each, and moduleVA is the stock end minus the 8-byte trailer.

The output pins of a recorded tree (moduleBytes, moduleSHA256, the two branch edits' 'after', BTHBytes, BTHSHA256) are not
checked here: build.py makes and compares them.

  python3 -I firmware/tests/bth_block_10722_test.py [--stock-bth <stock 1.0.7.22 nuttx_bth.bin>]

Host only: Xcode's clang preprocessor reads bth_state.h. No image is built and nothing touches a device.
"""
from pathlib import Path
import argparse, importlib.util, json, re, subprocess, sys

FW = Path(__file__).resolve().parents[1]
ap = argparse.ArgumentParser()
ap.add_argument('--stock-bth', type=Path)
args = ap.parse_args()

spec_mod = importlib.util.spec_from_file_location('bth_block_build', FW / 'build.py')
build = importlib.util.module_from_spec(spec_mod)
spec_mod.loader.exec_module(build)
spec = json.loads((FW / 'build-inputs.json').read_text())
fails = []
def check(ok, what):
    print(('ok   ' if ok else 'FAIL ') + what)
    if not ok:
        fails.append(what)

macros = subprocess.run(['xcrun', 'clang', '-E', '-dM', '-DTD_STOCK_10722=1', '-x', 'c', str(FW / 'bth-v1' / 'bth_state.h')],
                        capture_output=True, text=True, check=True).stdout
M = {m.group(1): int(m.group(2), 16) for m in re.finditer(r'#define (BTH_\w+) (0x[0-9a-fA-F]+)', macros)}
lit = lambda hexword: int.from_bytes(bytes.fromhex(hexword), 'little')

check(spec['stockBase'] == '1.0.7.22' and 'bth' in spec, 'the tree is 1.0.7.22 and has a bth block')
bth = spec.get('bth', {})
raw = {e['offset']: e for e in bth.get('edits', []) if e['kind'] == 'raw'}
check(set(raw) == {'0x2a1fc', '0x4e79c'} and bth.get('editCount') == len(bth.get('edits', [])) == 4,
      'four edits: rx B.W, motion BL and the two literals (.bss clear end at 0x2a1fc, heap start at 0x4e79c)')
if set(raw) == {'0x2a1fc', '0x4e79c'}:
    clear_old, clear_new = lit(raw['0x2a1fc']['before']), lit(raw['0x2a1fc']['after'])
    heap_old, heap_new = lit(raw['0x4e79c']['before']), lit(raw['0x4e79c']['after'])
    check(clear_old == M['BTH_ENABLE'] and M['BTH_ENABLE'] + 4 <= clear_new == M['BTH_PAD_END'] == clear_old + 8,
          'the clear now covers the enable word and ends at trace ring A (%#x -> %#x, the 8-byte pad)' % (clear_old, clear_new))
    check(heap_old == M['BTH_LAST_SEND'] and heap_new == M['BTH_HEAD_END'] and heap_new % 16 == 0,
          'the heap now starts at %#x (16-aligned), was %#x = the last-send time' % (heap_new, heap_old))
    words = [M['BTH_LAST_SEND'], M['BTH_LAST_SEND'] + 4, M['BTH_PREV'], M['BTH_PREV_1'], M['BTH_PREV_2']]
    check(M['BTH_PREV'] == M['BTH_LAST_SEND'] + 8 and M['BTH_PREV_1'] == M['BTH_PREV'] + 4 and M['BTH_PREV_2'] == M['BTH_PREV'] + 8
          and all(heap_old <= w and w + 4 <= heap_new for w in words),
          'last-send time and previous sample lie in the freed heap head [%#x, %#x)' % (heap_old, heap_new))

check(build.bth_module_flags({'bth': {}}) == [] and build.bth_module_flags({}) == ['-DTIO_BTH_MODULE=0'],
      'bth_module_flags: nothing with a bth block, -DTIO_BTH_MODULE=0 without')
flags = build.compile_flags(spec)
check('-DTIO_BTH_MODULE=0' not in flags and set(build.bth_module_flags(spec)) <= set(flags),
      "the tree's AP compile offers head motion (no -DTIO_BTH_MODULE=0)")
lock = (FW / 'src' / 'lock-v1' / 'lock_native.c').read_text()
check(re.search(r'^#ifndef TIO_BTH_MODULE\n#define TIO_BTH_MODULE 1\n#endif\n#define LOCK_MOTION TIO_BTH_MODULE$', lock, re.M) is not None,
      'lock_native.c: LOCK_MOTION is TIO_BTH_MODULE, default 1')

if args.stock_bth:
    b = args.stock_bth.read_bytes()
    check(int(bth['moduleVA'], 16) == build.BTH_CODE + len(b) - 8, 'moduleVA is the stock end minus the trailer')
    for e in bth['edits']:
        at = int(e['offset'], 16)
        check(at == int(e['address'], 16) - build.BTH_CODE and b[at:at + 4].hex() == e['before'], 'edit %s: before bytes are stock' % e['role'])
    for name, row in bth['stockSymbols'].items():
        at = (int(row['address'], 16) & ~1) - build.BTH_CODE
        check(b[at:at + len(row['bytes']) // 2].hex() == row['bytes'], 'stock symbol %s: bytes are stock' % name)
    for e in raw.values():
        check(b.count(bytes.fromhex(e['before'])) == 1, 'the literal %s occurs once in the stock BTH' % e['before'])
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('bth_block_10722_test: PASS (the 1.0.7.22 bth block makes the state homes of bth_state.h: the clear covers the enable '
      'word up to trace ring A, the heap starts above the last-send time and previous sample; the lock offers head motion '
      'exactly when the tree has a bth block%s)' % ('; edit and symbol bytes are stock' if args.stock_bth else ''))
