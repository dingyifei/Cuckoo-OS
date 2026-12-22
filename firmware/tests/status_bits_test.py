"""The status that the glasses send and the phone reads: one list of its caps bits (firmware/status-bits.json), and one wire. The
firmware and the phone each have their own copy of the codec, diagnostics.c, and the copies may differ. Offline, host compiles only.

  python3 -I firmware/tests/status_bits_test.py

The list holds each bit and each name once, with no gap. Every one-bit TD_CAP_ or TD_STATE_ #define in the firmware's
diagnostics.h and in the phone's copy is in the list at its bit, and every name in the list is defined on both sides. Then
the two codecs: a status with any combination of the bits above TMG24's is encoded by the firmware's codec and read back by
the phone's with the same caps word, and the first bit past the list is refused by both. And three replies with every field of the
status filled: both codecs make the same bytes of them, and each reads every field back from the other's bytes."""
import itertools
import json
from pathlib import Path
import re
import subprocess
import tempfile

FW = Path(__file__).resolve().parents[1]
SIDES = {'firmware': FW/'src'/'diagnostics-v1', 'phone': FW.parent/'ios-addon'}
TMG24 = 0xffff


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


def members(text):
    """The fields of a TDSample in a diagnostics.h, those of its two nested words by their full names, arrays without an index."""
    def of(name):
        body = re.sub(r'/\*.*?\*/', '', re.search(r'typedef struct \{([^{}]*)\} %s;' % name, text)[1], flags=re.S)
        for declaration in filter(None, (d.strip() for d in body.split(';'))):
            kind, names = declaration.split(None, 1)
            for field in (re.sub(r'\[.*', '', n.strip()) for n in names.split(',')):
                yield from ([field + '.' + inner for inner in of(kind)] if kind in ('TDBackupWord', 'TDWearWord') else [field])
    return sorted(of('TDSample'))


def check_wire(run, texts):
    """Every field of the status, from each side's codec to the other's; returns how many numbers a reply holds."""
    lines = {side: run(side, 'samples', []) for side in SIDES}
    assert len(lines['firmware']) == 3 and 'refused' not in lines['firmware'], 'the firmware refuses a reply that the test made'
    for one, two in zip(lines['firmware'], lines['phone'], strict=True):
        other = [i // 2 for i in range(0, one.index(' '), 2) if one[i:i + 2] != two[i:i + 2]]
        assert one == two, 'the wire is not the same: the two codecs make other bytes of the same reply, at %s' % other[:8]
    wires, fields = zip(*(line.split(' ', 1) for line in lines['firmware']))
    filled = [dict(f.split('=') for f in line.split()) for line in fields]
    for side, text in texts.items():
        assert members(text) == sorted({re.sub(r'\[.*', '', name) for name in filled[0]}), \
            '%s: status_bits_test.c does not fill exactly the fields of TDSample' % side
    # values[19] is the reserved metric, which the wire uses for the wear word.
    assert all(any(f[name] != '0' for f in filled) for name in filled[0] if name != 'values[19]'), 'a field is zero in every reply'
    for reader, writer in (('phone', 'firmware'), ('firmware', 'phone')):
        for want, got in zip(fields, run(reader, 'fields', wires), strict=True):
            other = [(w, g) for w, g in zip(want.split(), got.split()) if w != g]
            assert want.split() == got.split(), 'the %s reads the %s\'s status differently: sent and read %s' % (reader, writer, other[:3])
    return len(filled[0])


def check_codecs(bits, texts):
    new = [b['bit'] for b in bits if not TMG24 >> b['bit'] & 1]
    words = [TMG24 | sum(1 << b for b in c) for n in range(len(new) + 1) for c in itertools.combinations(new, n)]
    with tempfile.TemporaryDirectory(prefix='status-bits-') as tmp:
        def run(side, mode, lines):
            exe = Path(tmp)/side
            if not exe.exists():
                subprocess.run(['xcrun', 'clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-I', str(SIDES[side]),
                                str(FW/'tests'/'status_bits_test.c'), str(SIDES[side]/'diagnostics.c'), '-o', str(exe)], check=True)
            return subprocess.run([str(exe), mode], input='\n'.join(lines) + '\n', capture_output=True, text=True, check=True).stdout.splitlines()
        numbers = check_wire(run, texts)
        wires = run('firmware', 'encode', ['%x' % w for w in words])
        assert 'refused' not in wires, 'the firmware refuses a listed bit: its mask is not the list'
        assert run('phone', 'decode', wires) == ['%x' % w for w in words], 'the phone does not read the listed bits: its copy is not the firmware\'s'
        past = '%x' % (TMG24 | 1 << len(bits))
        assert [run(side, 'encode', [past]) for side in SIDES] == [['refused']] * 2, 'a bit past the list is accepted'
    return len(words), numbers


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
        check_side(side, bits, text)
    check_refusals(bits, texts['firmware'])
    n, numbers = check_codecs(bits, texts)
    print('PASS status bits: %d bits listed once, both headers agree with the list; %d caps words encoded by the firmware and read by the phone; bit %d refused; 8 bad cases refused; '
          'the same bytes from both codecs, and all %d numbers of a reply read back, each way' % (len(bits), n, len(bits), numbers))


if __name__ == '__main__':
    main()
