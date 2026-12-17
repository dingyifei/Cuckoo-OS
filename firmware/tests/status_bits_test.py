"""One list of the status's caps bits (firmware/status-bits.json) for the firmware and the phone. Offline, host compiles only.

  python3 -I firmware/tests/status_bits_test.py

The list holds each bit and each name once, with no gap. Every one-bit TD_CAP_ or TD_STATE_ #define in the firmware's
diagnostics.h and in the phone's copy is in the list at its bit, and every name in the list is defined on the phone. This
tree's firmware stays TMG26's, so it defines the first FIRMWARE_BITS of the list and no other; the rest belong to TMG27,
whose phone goes on first. Then the two codecs: a status with any combination of the bits above TMG24's is encoded by the
firmware's codec (by the phone's copy when it has a later bit) and read back by the phone's with the same caps word, and
each side refuses the first bit past its own."""
import itertools
import json
from pathlib import Path
import re
import subprocess
import tempfile

FW = Path(__file__).resolve().parents[1]
SIDES = {'firmware': FW/'src'/'diagnostics-v1', 'phone': FW.parent/'ios-addon'}
TMG24 = 0xffff
FIRMWARE_BITS = 19   # TMG26: bits 0 to 18. Goes when the trees join.


def check_list(bits):
    numbers = [b['bit'] for b in bits]
    names = [b['define'] for b in bits if b['define']]
    assert len(numbers) == len(set(numbers)), 'a bit is listed twice: %s' % sorted(n for n in set(numbers) if numbers.count(n) > 1)
    assert len(names) == len(set(names)), 'a name is listed twice'
    assert sorted(numbers) == list(range(len(numbers))) and len(numbers) <= 32, 'the listed bits have a gap'
    assert all(b['meaning'].strip() for b in bits), 'a bit has no meaning'


def defines(text):
    """{name: value} of the one-bit defines; a TD_CAP_ or TD_STATE_ define in any other form fails."""
    out = {}
    for name, value in re.findall(r'^#define (TD_(?:CAP|STATE)_\w+)\s+(.+?)\s*(?:/\*.*)?$', text, re.M):
        m = re.fullmatch(r'\(1u<<(\d+)\)|0x([0-9a-fA-F]+)u', value)
        assert m, '%s: write it as (1u<<n)' % name
        out[name] = 1 << int(m[1]) if m[1] else int(m[2], 16)
    return out


def check_side(side, bits, text):
    listed = {b['define']: 1 << b['bit'] for b in bits if b['define']}
    found = defines(text)
    assert len(set(found.values())) == len(found), '%s: two names share a bit' % side
    for name, value in found.items():
        assert name in listed, '%s: %s is not in status-bits.json' % (side, name)
        assert listed[name] == value, '%s: %s is %#x, the list says %#x' % (side, name, value, listed[name])
    assert set(listed) == set(found), '%s: listed but not defined: %s' % (side, sorted(set(listed) - set(found)))


def check_codecs(bits):
    new = [b['bit'] for b in bits if not TMG24 >> b['bit'] & 1]
    words = [TMG24 | sum(1 << b for b in c) for n in range(len(new) + 1) for c in itertools.combinations(new, n)]
    with tempfile.TemporaryDirectory(prefix='status-bits-') as tmp:
        def run(side, mode, lines):
            exe = Path(tmp)/side
            if not exe.exists():
                subprocess.run(['xcrun', 'clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-I', str(SIDES[side]),
                                str(FW/'tests'/'status_bits_test.c'), str(SIDES[side]/'diagnostics.c'), '-o', str(exe)], check=True)
            return subprocess.run([str(exe), mode], input='\n'.join(lines) + '\n', capture_output=True, text=True, check=True).stdout.split()
        for side, part in (('firmware', [w for w in words if not w >> FIRMWARE_BITS]), ('phone', words)):
            wires = run(side, 'encode', ['%x' % w for w in part])
            assert 'refused' not in wires, 'the %s codec refuses a listed bit: its mask is not the list' % side
            assert run('phone', 'decode', wires) == ['%x' % w for w in part], 'the phone does not read the listed bits: its copy is not the firmware\'s'
        for side, count in (('firmware', FIRMWARE_BITS), ('phone', len(bits))):
            assert run(side, 'encode', ['%x' % (TMG24 | 1 << count)]) == ['refused'], 'a bit past the %s\'s is accepted' % side
    return len(words)


def check_refusals(bits, text):
    def refused(what, f, *a):
        try:
            f(*a)
        except AssertionError:
            return
        raise SystemExit('FAIL: accepted: ' + what)
    last = bits[-1]
    refused('a bit listed twice', check_list, bits + [dict(last, define='TD_CAP_OTHER')])
    refused('a name listed twice', check_list, bits + [dict(last, bit=last['bit'] + 1)])
    refused('a gap', check_list, bits + [dict(last, bit=last['bit'] + 2, define='TD_CAP_OTHER')])
    refused('an unlisted bit in a header', check_side, 'test', bits, text + '\n#define TD_CAP_OTHER (1u<<%d)\n' % (last['bit'] + 1))
    refused('a second name for a listed bit', check_side, 'test', bits, text + '\n#define TD_CAP_OTHER (1u<<%d)\n' % last['bit'])
    refused('a listed bit at another place', check_side, 'test', bits, text.replace('(1u<<%d)' % last['bit'], '(1u<<%d)' % (last['bit'] + 1)))
    refused('a listed name without a define', check_side, 'test', bits[:-1] + [dict(last, define='TD_CAP_OTHER')], text)
    refused('a define in another form', check_side, 'test', bits, text + '\n#define TD_CAP_OTHER (1<<%d)\n' % (last['bit'] + 1))


def main():
    bits = json.loads((FW/'status-bits.json').read_text())['bits']
    check_list(bits)
    texts = {side: (folder/'diagnostics.h').read_text() for side, folder in SIDES.items()}
    for side, text in texts.items():
        check_side(side, bits[:FIRMWARE_BITS] if side == 'firmware' else bits, text)
    check_refusals(bits, texts['phone'])
    n = check_codecs(bits)
    print('PASS status bits: %d bits listed once, the phone\'s header agrees with the list, the firmware\'s with its first %d; %d caps words read by the phone; bit %d refused; 8 bad cases refused' % (len(bits), FIRMWARE_BITS, n, len(bits)))


if __name__ == '__main__':
    main()
