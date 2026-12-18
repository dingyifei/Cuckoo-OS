"""Head-motion rx stub, as assembled: the stores that bth_rx_hook (bth-v1/bth_motion.S) makes at "motion on".

tests/bth_motion_test.c models the stub in C (motion_on()); it cannot see the assembly, so deleting the zeroing of the
last-send time from bth_motion.S left it green. This test assembles bth_motion.S with the host LLVM, once per stock base,
reads the object's stores in bth_rx_hook in text order, and compares them with what the design says the "on" path writes:

  1.0.6.11  the previous sample set to NaN (3 words), then the enable word.  No store to the last-send time: stock's reset
            path zeroes it (bth_state.h).
  1.0.7.22  the previous sample set to NaN (3 words), then the last-send time zeroed (both halves of the u64), then the
            enable word. The last-send time sits in RAM that nothing clears at reset, so the zeroing must come before
            the enable store (the body reads the time only while the enable word is nonzero).

The model is a linear walk over the stub: ldr rN,=literal (the literal pool word is read from the object), movs rN,#imm,
and str rA,[rB{,#off}]. Anything else a walk meets leaves its destination register unknown, and a store through an
unknown register or of an unknown value never equals an expected store, so the test fails on it. The "off" path of the
stub (type 0x08, on = 0) jumps over every store but the enable word's, so the linear order is the "on" order.

It also reads bth_motion_hook, the gate in front of the motion body: its first three instructions must load the enable
word's address from the pool, load the word and cbnz on it. On 1.0.7.22 the last-send time and the previous sample sit
in RAM that holds garbage after a boot, so the gate reading any other word than the one the "on" path stores last would
let the body run on that garbage while the phone has not sent "on" (and the hook must be off after every boot).

  python3 -I firmware/tests/bth_motion_asm_test.py [--bth-dir DIR]     (DIR: a copy of firmware/bth-v1, to try a change)

Host only: Xcode's clang and llvm-objdump (xcrun). No firmware image is built and nothing touches a device.
"""
from pathlib import Path
import argparse, re, struct, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
ap = argparse.ArgumentParser()
ap.add_argument('--bth-dir', type=Path, default=FW / 'bth-v1')
args = ap.parse_args()

NAN = 0x7fc00000
# (base, extra defines, the stores of the "on" path in text order: (address, value))
EXPECTED = [
    ('1.0.6.11', [], [(0x2304e534, NAN), (0x2304e538, NAN), (0x2304e53c, NAN),
                      (0x2304e530, 1)]),
    ('1.0.7.22', ['-DTD_STOCK_10722=1'], [(0x2304ea40, NAN), (0x2304ea44, NAN), (0x2304ea48, NAN),
                                          (0x2304ea38, 0), (0x2304ea3c, 0),
                                          (0x2304e8d8, 1)]),
]
SECTION = '.text.bth_entry'
ARM = ['xcrun', 'clang', '--target=arm-none-eabi', '-mcpu=cortex-m33+nodsp', '-mthumb', '-mfloat-abi=hard',
       '-mfpu=fpv5-sp-d16', '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror']


def section_bytes(path, name):
    """The bytes of one section of an ELF32 little-endian object."""
    data = path.read_bytes()
    shoff, = struct.unpack_from('<I', data, 0x20)
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x2e)
    def header(i):
        return struct.unpack_from('<IIIIIIIIII', data, shoff + i * shentsize)
    strtab = header(shstrndx)
    for i in range(shnum):
        sh_name, _, _, _, sh_offset, sh_size = header(i)[:6]
        at = strtab[4] + sh_name
        if data[at:data.index(b'\0', at)].decode() == name:
            return data[sh_offset:sh_offset + sh_size]
    raise SystemExit('FAIL no section %s in %s' % (name, path))


def num(text):
    return int(text, 16) if text.lower().startswith('0x') else int(text)


def stores(obj):
    """The stores bth_rx_hook makes, in text order, as (address or None, value or None)."""
    pool = section_bytes(obj, SECTION)
    text = subprocess.run(['xcrun', 'llvm-objdump', '-d', '--no-show-raw-insn', '--disassemble-symbols=bth_rx_hook', str(obj)],
                          capture_output=True, text=True, check=True).stdout
    regs, found, seen = {}, [], 0
    for line in text.splitlines():
        m = re.match(r'\s+([0-9a-f]+):\s+(\S+)\s*(.*)', line)
        if not m:
            continue
        seen += 1
        op, rest = m.group(2), m.group(3)
        if op == 'ldr' and (lit := re.match(r'(r\d+), \[pc, #\S+\]\s+@ (0x[0-9a-f]+)', rest)):
            regs[lit.group(1)] = struct.unpack_from('<I', pool, int(lit.group(2), 16))[0]
        elif op == 'movs' and (imm := re.match(r'(r\d+), #(\S+)$', rest)):
            regs[imm.group(1)] = num(imm.group(2))
        elif op == 'str' and (st := re.match(r'(r\d+), \[(r\d+)(?:, #(\S+))?\]$', rest)):
            base = regs.get(st.group(2))
            found.append((None if base is None else base + (num(st.group(3)) if st.group(3) else 0), regs.get(st.group(1))))
        elif op.startswith('b') or op == 'cmp':   # b, b.w, beq, bne, cmp: no register written
            pass
        else:
            first = rest.split(',')[0].strip()   # a load from a message field (ldr r3,[r4,#4], ldrb ...) and the like
            if re.fullmatch(r'r\d+', first):
                regs.pop(first, None)
    if not seen:
        raise SystemExit('FAIL no instructions found for bth_rx_hook in the objdump of %s' % obj)
    return found


def gate(obj, pool):
    """bth_motion_hook's first three instructions as (enable address or None, ok): ldr rX,=ENABLE; ldr rX,[rX]; cbnz rX."""
    text = subprocess.run(['xcrun', 'llvm-objdump', '-d', '--no-show-raw-insn', '--disassemble-symbols=bth_motion_hook', str(obj)],
                          capture_output=True, text=True, check=True).stdout
    ins = [(m.group(2), m.group(3).strip()) for m in (re.match(r'\s+([0-9a-f]+):\s+(\S+)\s*(.*)', l) for l in text.splitlines()) if m]
    if len(ins) < 3 or ins[0][0] != 'ldr' or not (lit := re.match(r'(r\d+), \[pc, #\S+\]\s+@ (0x[0-9a-f]+)', ins[0][1])):
        return None, False
    reg, address = lit.group(1), struct.unpack_from('<I', pool, int(lit.group(2), 16))[0]
    ok = ins[1] == ('ldr', '%s, [%s]' % (reg, reg)) and ins[2][0] == 'cbnz' and ins[2][1].startswith(reg + ',')
    return address, ok


fails = []
with tempfile.TemporaryDirectory(prefix='bth-motion-asm-') as tmp:
    for base, defines, want in EXPECTED:
        obj = Path(tmp) / ('rx-%s.o' % base)
        r = subprocess.run(ARM + defines + ['-I', str(args.bth_dir), '-I', str(FW / 'src/lock-v1'), '-c',
                                            str(args.bth_dir / 'bth_motion.S'), '-o', str(obj)], capture_output=True, text=True)
        if r.returncode:
            fails.append('%s: bth_motion.S does not assemble: %s' % (base, r.stderr.strip()))
            continue
        enable, ok = gate(obj, section_bytes(obj, SECTION))
        if not ok or enable != want[-1][0]:
            fails.append('%s: bth_motion_hook does not gate the body on the enable word %s (reads %s, sequence %s)' %
                         (base, hex(want[-1][0]), '?' if enable is None else hex(enable), 'ok' if ok else 'not ldr/ldr/cbnz'))
        else:
            print('ok   %s: bth_motion_hook runs the body only while the word at %s is nonzero' % (base, hex(enable)))
        got = stores(obj)
        if got != want:
            fmt = lambda s: ', '.join('%s<-%s' % ('?' if a is None else hex(a), '?' if v is None else hex(v)) for a, v in s)
            fails.append('%s: the "on" path of bth_rx_hook stores [%s], expected [%s]' % (base, fmt(got), fmt(want)))
        else:
            print('ok   %s: bth_rx_hook "on" stores %d words in this order: %s' %
                  (base, len(got), ', '.join(hex(a) for a, _ in got)))
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('bth_motion_asm_test: PASS (the assembled rx stub primes prev with NaN, on 1.0.7.22 zeroes the last-send time before '
      'the enable store, and on 1.0.6.11 stores nothing to it; the motion hook gates the body on that enable word)')
