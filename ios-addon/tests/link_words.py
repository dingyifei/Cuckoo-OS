#!/usr/bin/env python3
"""The Bluetooth state words of the link rule (TIOOTAFlashObserveLink), compared with the ones RayNeo AI itself builds.

usage: link_words.py <ios-addon> <stock Runner.app>...

Short Swift strings stand nowhere in the binary as text: code puts them together in x0 and x1. So the code of the app's own word table (one
case per word) is followed, for the stock versions whose table is known below. Each app must have exactly the words that
tests/TMG4WizardTests.m runs through the rule, and the one word the rule lets stand. A typo in either file fails here."""
import plistlib
import re
import struct
import sys
from pathlib import Path

BASE = 0x100000000
# The function that names a state, right after its prologue: (version, build) -> address.
TABLE = {('1.0.21', '1'): 0x102dfaa14, ('1.0.37', '557'): 0x102f86d7c}
RET, MASK = 0xd65f03c0, (1 << 64) - 1


def bitmask(n, immr, imms):
    """The immediate of a 64-bit logical instruction."""
    length = (n << 6 | (~imms & 0x3f)).bit_length() - 1
    size = 1 << length
    ones, turn = (imms & (size - 1)) + 1, immr & (size - 1)
    part = (1 << ones) - 1
    part = (part >> turn | part << (size - turn)) & ((1 << size) - 1)
    return sum(part << at for at in range(0, 64, size))


def step(word, at, r):
    """Follows the few instructions a string is built with; any other one that writes a register makes it unknown."""
    d, n = word & 31, word >> 5 & 31
    if word & 0xff800000 == 0xd2800000: r[d] = (word >> 5 & 0xffff) << (word >> 21 & 3) * 16
    elif word & 0xff800000 == 0xf2800000:
        shift = (word >> 21 & 3) * 16
        if r.get(d) is not None: r[d] = r[d] & ~(0xffff << shift) & MASK | (word >> 5 & 0xffff) << shift
    elif word & 0x9f000000 == 0x90000000:
        pages = (word >> 5 & 0x7ffff) << 2 | word >> 29 & 3
        r[d] = (at & ~0xfff) + ((pages ^ 0x100000) - 0x100000 << 12)
    elif word & 0xff800000 in (0x91000000, 0xd1000000):
        value = (word >> 10 & 0xfff) << (12 if word >> 22 & 1 else 0)
        r[d] = None if r.get(n) is None else (r[n] + (value if word & 0xff800000 == 0x91000000 else -value)) & MASK
    elif word & 0xff800000 == 0xb2000000:
        r[d] = None if r.get(n) is None else r[n] | bitmask(word >> 22 & 1, word >> 16 & 63, word >> 10 & 63)
    else: r[d] = None


def text(data, x0, x1):
    """A Swift string in two registers: up to 15 bytes in place, or a literal elsewhere in the image."""
    if x0 is None or x1 is None: return None
    if x1 >> 60 == 0xe:
        raw = (x0.to_bytes(8, 'little') + x1.to_bytes(8, 'little'))[:x1 >> 56 & 15]
    elif x1 >> 63 and x0 >> 60 == 0xd:
        at = (x1 & ~(1 << 63)) + 32 - BASE
        raw = data[at:at + (x0 & 0xffffffff)]
    else: return None
    return raw.decode('ascii', 'replace')


def words(data, start):
    """Every case of the table: from the jump on, each run up to a return, with the registers as they were at the jump."""
    at, r = start, {}
    while True:
        word = struct.unpack_from('<I', data, at - BASE)[0]; at += 4
        if word & 0xfffffc1f == 0xd61f0000: break
        assert word != RET and at - start < 0x100, 'the word table is not where it was'
        step(word, at - 4, r)
    first = text(data, r.get(0), r.get(1))   # one case only returns: its word is ready before the jump
    assert first, 'the word table is not where it was'
    found, case = [first], dict(r)
    while at - start < 0x400:
        word = struct.unpack_from('<I', data, at - BASE)[0]; at += 4
        if word != RET: step(word, at - 4, case); continue
        value = text(data, case.get(0), case.get(1))
        if value is None or not re.fullmatch(r'[a-zA-Z]{4,20}', value): break   # the next function
        found.append(value); case = dict(r)
    return found


def main():
    addon, apps = Path(sys.argv[1]), sys.argv[2:]
    test = re.search(r'static NSArray \*Words\(void\)\{return @\[(.*?)\];\}', (addon / 'tests/TMG4WizardTests.m').read_text()).group(1)
    tried = re.findall(r'@"(\w+)"', test)
    assert tried.pop() == 'anything' and len(set(tried)) == len(tried), 'Words() ends with the word nobody knows'
    stands = re.findall(r'\[event\[@"newState"\] isEqual:@"(\w+)"\]', (addon / 'ExperimentalOTAFlash.m').read_text())
    assert stands == ['authSuccess'], stands
    assert apps
    for app in apps:
        info = plistlib.loads((Path(app) / 'Info.plist').read_bytes())
        version = info['CFBundleShortVersionString'], info['CFBundleVersion']
        assert version in TABLE, f'no word table known for RayNeo AI {version[0]} ({version[1]}): find it and add it here'
        own = words((Path(app) / 'Runner').read_bytes(), TABLE[version])
        assert len(own) == len(set(own)) and set(own) == set(tried + stands), f'{version[0]}: only in the app {sorted(set(own) - set(tried + stands))}, only here {sorted(set(tried + stands) - set(own))}'
        print(f'PASS link words: RayNeo AI {version[0]} builds the {len(own)} words the link rule is tested with')


if __name__ == '__main__':
    main()
