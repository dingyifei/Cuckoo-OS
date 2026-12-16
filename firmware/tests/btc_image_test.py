"""The embedded controller file (src/btc-fallback-v1) against the stock AP, and against a built ZIP when one is given. Offline.

  python3 -I firmware/tests/btc_image_test.py --stock STOCK.zip [--zip BUILT.zip [--built BUILD_DIR]]

On the stock AP: the loader is the one this module was written for; its log call at the hook is reached only from the two
error branches, so a start with a good file never gets there. The scan for other ways in covers the whole AP: BL and B.W from any
halfword, the shorter branches from as far as they reach, and aligned words that hold an address in the block; not covered
are addresses computed at run time. The size, CRC, word count and fixed words in btc_fallback.h are the loader's own, and
the stock file has that CRC and those words. The three LDR rows load the loader's buffer, its already-loaded byte, which
only the loader uses, and the storage status word, which it tests first. On build.py: a changed, missing or doubled
controller file is refused. On a built ZIP: in the loader and in its callers only the four hook
bytes differ from stock, they call the thunk, and the AP holds the stock file exactly once, inside the module. The thunk is
pinned whole: it hands the error and the loader's two outputs on and the result back."""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import struct
import zipfile
import zlib

FW = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('btc_image_build', FW/'build.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
FLASH = build.FLASH
ROLE = 'Call site btc_load_failed'
POOL = 14             # literal words after the loader's code; its caller starts right after them


def halfwords(ap, start, end):
    """(address, first halfword, second halfword or None) of each instruction of [start, end)."""
    at = start
    while at < end:
        h1 = struct.unpack_from('<H', ap, at - FLASH)[0]
        wide = (h1 >> 11) in (0x1d, 0x1e, 0x1f)
        yield at, h1, struct.unpack_from('<H', ap, at - FLASH + 2)[0] if wide else None
        at += 4 if wide else 2


def target(at, h1, h2):
    """(target, conditional) of a direct branch that is not a call, or None."""
    def signed(v, bits):
        return v - (1 << bits) if v >> (bits - 1) & 1 else v
    if h2 is None:
        if h1 & 0xf000 == 0xd000 and (h1 >> 8 & 15) < 14:
            return at + 4 + signed(h1 & 0xff, 8) * 2, True
        if h1 & 0xf800 == 0xe000:
            return at + 4 + signed(h1 & 0x7ff, 11) * 2, False
        if h1 & 0xf500 == 0xb100:
            return at + 4 + ((h1 >> 9 & 1) << 6 | (h1 >> 3 & 31) << 1), True
        return None
    if h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0x8000 and (h1 >> 6 & 15) < 14:
        s, j1, j2 = h1 >> 10 & 1, h2 >> 13 & 1, h2 >> 11 & 1
        return at + 4 + signed(s << 20 | j2 << 19 | j1 << 18 | (h1 & 63) << 12 | (h2 & 0x7ff) << 1, 21), True
    if h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0x9000:
        return build.bl_target(at, struct.pack('<HH', h1, h2 | 0x4000)), False
    return None


def ldr_literal(ap, ins):
    h1, h2 = struct.unpack_from('<HH', ap, ins - FLASH)
    assert h1 == 0xf8df or h1 & 0xf800 == 0x4800, 'not an LDR (literal)'
    return struct.unpack_from('<I', ap, ((ins + 4) & ~3) + (h2 & 0xfff if h1 == 0xf8df else (h1 & 0xff) * 4) - FLASH)[0]


def ways_in(ap, block, start, end):
    """Branches and pointers outside [start, end) that reach the block: [(address, what)]. Every halfword is taken as an
    instruction start, so a hit can be data that only looks like a branch; there is none on the stock AP."""
    found = []
    for at in range(0, len(ap) - 4, 2):
        a = FLASH + at
        if start <= a < end:
            continue
        h1, h2 = struct.unpack_from('<HH', ap, at)
        if h1 & 0xf800 == 0xf000 and h2 & 0x9000 == 0x9000 and build.bl_target(a, struct.pack('<HH', h1, h2 | 0x4000)) in block:
            found.append((a, 'BL or B.W'))
        near = abs(a - block[0])
        if near < 0x1000 or near < 0x110000 and h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0x8000:
            for t in (target(a, h1, None), target(a, h1, h2) if h1 & 0xf800 == 0xf000 else None):
                if t and t[0] in block:
                    found.append((a, 'a shorter branch'))
        if struct.unpack_from('<I', ap, at)[0] & ~1 in block:
            found.append((a, 'a word with its address'))
    return sorted(set(found))


def check_stock(ap, rows, links):
    site = int(next(e for e in rows['edits'] if e['role'] == ROLE)['address'], 16)
    start = site - 0x10c                       # the loader: entry to the last branch, then its literals
    end = site + 0x54
    code = ap[start - FLASH:end - FLASH]
    assert code[:4] == bytes.fromhex('2de9f04f'), 'the loader entry moved'
    ins = list(halfwords(ap, start, end))
    assert ins[-1][0] + 2 == end and any(a == site for a, _, _ in ins)
    # The error block is [site - 8, site + 6): log, then the jump to the common exit. Who gets there?
    block = range(site - 8, site + 6)
    into = [(a, t) for a, h1, h2 in ins for t in [target(a, h1, h2)] if t and t[0] in block]
    assert [t for _, t in into] == [(site - 8, True)] * 2, 'the error block has other ways in: %s' % into
    before = [x for x in ins if x[0] < site - 8][-1]
    assert target(*before) and not target(*before)[1], 'the code before the error block falls into it'
    for a, _ in into:                          # both are BNE right after CMP r4, #0: r4 is the error
        assert ap[a - 2 - FLASH:a - FLASH] == b'\x00\x2c' and ap[a + 1 - FLASH] == 0xd1
    assert ap[site - 8 - FLASH:site - 6 - FLASH] == b'\x23\x46', 'mov r3, r4 expected'
    others = ways_in(ap, block, start, end)
    assert not others, 'the error block has ways in from outside the loader: %s' % [(hex(a), w) for a, w in others]
    # r6 and r7 (the outputs) are written once each, at entry, until the pop.
    moves = [a for a, h1, h2 in ins if h2 is None and h1 in (0x4606, 0x460f)]
    assert moves == [start + 4, start + 0xa], 'the output pointers are not set at entry only'
    pool = struct.unpack_from('<%dI' % POOL, ap, end - FLASH)
    header = (FW/'src/btc-fallback-v1/btc_fallback.h').read_text()
    size = int(re.search(r'BTCFB_BYTES (0x[0-9a-f]+)u', header).group(1), 16)
    crc = int(re.search(r'BTCFB_CRC (0x[0-9a-f]+)u', header).group(1), 16)
    tail = [int(x, 16) for x in re.findall(r'0x[0-9a-f]+', re.search(r'BTCFB_TAIL \{(.*)\}', header).group(1))]
    buffer = ldr_literal(ap, links['btc_stock_buffer_ldr'] & ~1)
    loaded = ldr_literal(ap, links['btc_stock_loaded_ldr'] & ~1)
    for name, value in (('size', size), ('CRC', crc), ('word count', size // 4), ('buffer', buffer), ('first fixed word', tail[0]),
                        ('last fixed word', tail[3]), ('end of buffer', buffer + size - 16 - 0x630)):
        assert value in pool, 'the loader does not use this %s: %#x' % (name, value)
    assert ap.count(struct.pack('<I', loaded)) == 1, 'the already-loaded byte is used outside the loader'
    # The storage status word: the first branch into the block is LDR r3, =word; LDR r4, [r3]; CMP r4, #0; BNE.
    row = links['btc_stock_storage_ldr'] & ~1
    storage = ldr_literal(ap, row)
    assert row == into[0][0] - 6 and ap[row + 1 - FLASH] == 0x4b and ap[row + 2 - FLASH:row + 6 - FLASH] == bytes.fromhex('1c68002c'), \
        'the first branch into the error block is not the storage status test'
    test = (FW/'tests/btc_fallback_test.c').read_text()
    for name, value in (('BUFFER', buffer), ('LOADED', loaded), ('STORAGE', storage)):
        assert int(re.search(r'BTCFB_TEST_%s (0x[0-9a-f]+)u' % name, test).group(1), 16) == value, 'btc_fallback_test.c: %s is not the loader\'s' % name
    assert tail[1] == tail[0] + size and tail[2] == (tail[1] + 0xf8000000 - 0x12a00 - 0x27) & 0xffffffff
    return site, start, end, size, crc, tail


def check_build(files, base):
    data = build.embedded_controller(files, base)
    def refused(what, f, *a):
        try:
            f(*a)
        except AssertionError:
            return
        raise SystemExit('FAIL: accepted: ' + what)
    changed = bytearray(data)
    changed[1000] ^= 1
    refused('a changed file', build.embedded_controller, {'bt_controller.bin': bytes(changed)}, base)
    refused('a short file', build.embedded_controller, {'bt_controller.bin': data[:-1]}, base)
    refused('another base', build.embedded_controller, files, '1.0.5.12')
    pad = bytes(128)
    good = pad + data + pad
    build.audit_embedded_controller(files, good, 64, len(good) - 64, base)
    refused('no file in the AP', build.audit_embedded_controller, files, pad + bytes(changed) + pad, 64, len(good) - 64, base)
    refused('two files in the AP', build.audit_embedded_controller, files, good + good, 64, 2 * len(good) - 64, base)
    refused('a file outside the module', build.audit_embedded_controller, files, good, 192, len(good) - 192, base)
    refused('a file cut by the module end', build.audit_embedded_controller, files, good, 64, len(data), base)
    listed = {'sources': [{'source': 'a.c'}, {'source': build.EMBEDDED_CONTROLLER_SOURCE}]}
    assert build.embeds_controller(listed) and not build.embeds_controller({'sources': listed['sources'][:1]}), 'embedding must follow the sources list'
    return data


def check_status_call(module, base, symbols):
    """The glasses' status must ask btcfb_in_use: an #if on an undefined name would drop bit 18 without an error."""
    to = symbols['btcfb_in_use'] & ~1
    calls = [base + at for at in range(0, len(module) - 3, 2) if build.bl_target(base + at, module[at:at + 4]) == to]
    functions = sorted((v & ~1, n) for n, v in symbols.items())   # static functions have no Thumb bit in the map
    callers = [max(f for f in functions if f[0] <= c)[1] for c in calls]
    source = (FW/'src/diagnostics-v1/diagnostics_service.c').read_text()
    assert callers and all(re.search(r'\b%s\(' % re.escape(n), source) for n in callers), 'the diagnostics service does not call btcfb_in_use (callers: %s)' % callers


def thunk_fault(ap, at, module, handler=None):
    """What is wrong with the thunk at `at` (src/btc-fallback-v1/btc_fallback_thunk.S), or None. handler: btcfb_load_failed, when known."""
    code = ap[at - FLASH:at - FLASH + 20]
    if code[:2] != bytes.fromhex('08b5') or build.bl_target(at + 2, code[2:6]) != build.link_symbols()['btc_stock_trace'] & ~1:
        return 'it does not start with push {r3, lr} and stock\'s log call'
    if code[6:12] != bytes.fromhex('204631463a46'):
        return 'it does not hand on the error (r4) and the loader\'s two outputs (r6, r7)'
    to = build.bl_target(at + 12, code[12:16])
    if to is None or not (module <= to < FLASH + len(ap)) or handler is not None and to != handler & ~1:
        return 'it does not call btcfb_load_failed'
    return None if code[16:] == bytes.fromhex('044608bd') else 'it does not put the result back in r4 and return'


def check_thunk(ap, at, module, handler):
    fault = thunk_fault(ap, at, module, handler)
    assert not fault, 'the thunk: ' + fault
    for i in range(0, 20, 2):                  # each halfword in turn as a NOP, then a return right after the log call
        assert thunk_fault(ap[:at - FLASH + i] + b'\x00\xbf' + ap[at - FLASH + i + 2:], at, module, handler), 'a thunk without its halfword %d was accepted' % i
    assert thunk_fault(ap[:at - FLASH + 6] + bytes.fromhex('08bd') + ap[at - FLASH + 8:], at, module, handler), 'a thunk that returns after the log call was accepted'


def check_zip(path, built, stock_ap, data, site, start, end, pins):
    ap = zipfile.ZipFile(path).read('nuttx_ap.bin')
    for lo, hi in ((start - 0x14, end + 4 * POOL), (end + 4 * POOL, end + 0x178), (site - 0xd7dc, site - 0xd6e4)):   # loader, its caller, btdrv_start_bt
        diff = [a for a in range(lo, hi) if ap[a - FLASH] != stock_ap[a - FLASH]]
        assert all(site <= a < site + 4 for a in diff), 'bytes besides the hook differ from stock: %s' % [hex(a) for a in diff]
    to = build.bl_target(site, ap[site - FLASH:site - FLASH + 4])
    module = int(pins['moduleVA'], 16)
    assert to is not None and module <= to < FLASH + len(ap), 'the hook does not call the module'
    symbols = json.loads((built/'symbols.json').read_text()) if built else {}
    check_thunk(ap, to, module, symbols.get('btcfb_load_failed'))
    if built:
        assert 'btcfb_load_failed' in symbols, 'the build has no btcfb_load_failed'
        assert symbols['btc_load_failed_thunk'] & ~1 == to, 'the hook does not call btc_load_failed_thunk'
        code = ap[module - FLASH:symbols['btcfb_file'] - FLASH]
        check_status_call(code, module, symbols)
        calls = [i for i in range(0, len(code) - 3, 2) if build.bl_target(module + i, code[i:i + 4]) == symbols['btcfb_in_use'] & ~1]
        for i in calls:
            code = code[:i] + bytes.fromhex('00bf00bf') + code[i + 4:]
        try:
            check_status_call(code, module, symbols)
        except AssertionError:
            pass
        else:
            raise SystemExit('FAIL: a build without the btcfb_in_use call was accepted')
        at = symbols['btcfb_file'] - FLASH
        assert ap[at:at + len(data)] == data, 'btcfb_file is not the stock file'
    assert ap.count(data) == 1
    return to


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--stock', type=Path, required=True)
    p.add_argument('--zip', type=Path)
    p.add_argument('--built', type=Path)
    a = p.parse_args()
    pins = json.loads((FW/'build-inputs.json').read_text())
    files, _ = build.safe_zip(a.stock, pins['stockZIP'], pins['stockBase'])
    ap = files['nuttx_ap.bin']
    site, start, end, size, crc, words = check_stock(ap, pins['newOnly'], build.link_symbols())
    data = check_build(files, pins['stockBase'])
    assert len(data) == size and zlib.crc32(data) ^ 0xffffffff == crc and list(struct.unpack('<4I', data[-16:])) == words, \
        'the stock controller file does not pass the checks in btc_fallback.h'
    inside = [e['role'] for e in pins['edits'] if start - 0x14 <= int(e['address'], 16) < end + 0x178]
    assert build.embeds_controller(pins), 'the tree has the hook but does not embed the file'
    assert inside == [ROLE], 'other edits in the loader: %s' % inside
    tail = ''
    if a.zip:
        tail = '; built: the hook calls %#x, the thunk hands the result back (11 broken ones refused), the rest of the loader is stock, the file is in the AP once%s' % (check_zip(a.zip, a.built, ap, data, site, start, end, pins), ', the diagnostics service calls btcfb_in_use' if a.built else '')
    print('PASS btc image: the hook at %#x is reached only from the loader\'s two error branches, nothing else in the AP points there; constants and literals are the loader\'s, the stock file passes them; 7 bad inputs refused%s' % (site, tail))


if __name__ == '__main__':
    main()
