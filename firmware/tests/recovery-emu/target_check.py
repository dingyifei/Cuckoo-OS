"""Host build check of the backup refresh target code (lane C1). No image, no ZIP, no device.

  python3 -I -B target_check.py <empty scratch directory> [<llvm bin directory>]

Compiles src/recovery-v1's target sources (with dump-v1's MD5 and the image's __aeabi helpers) with build.py's own compile flags, in the tree's emulator
profile and again without the emulator defines, links them alone against link.ld with a zero table in place of the
build's br_image_table, and checks:
  - nothing is undefined, so every stock call resolves to a link.ld row;
  - every link.ld row the objects call is a ledger function of firmware-research/recovery-10722/abi.json at the same
    address (by name, or for the tree's older rows by address), or one of the tree's shared runtime rows;
  - build.recovery_entry (which build() runs on the real module) finds rw_worker_entry defined once, a global function
    in .text that shares its address with no other, and refuses four planted symbol tables; build.py's link passes
    no --icf (nothing folds it);
  - the walk's initializer and the spawn check both use rw_worker_entry with its Thumb bit (movw/movt or a .rodata
    word), and the masked handler is a few instructions with no call;
  - the linked .text and .rodata sizes, the AP cost of this code without the table.
The image check (the symbol in the real module, the table's answers) is job 01's and the emulator's."""
import importlib.util
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys

FW = Path(__file__).resolve().parents[2]
SOURCES = ['recovery-v1/' + n + '.c' for n in ('backup_refresh', 'backup_manifest', 'storage', 'worker', 'launcher',
                                                 'target_io', 'target_launch', 'task_walk')] + [
    'dump-v1/dump_md5.c', 'app-runtime-v1/app_abi.S']   # the image's extras carry app_abi.S (the __aeabi_mem* helpers)
SHARED = {'memcpy', 'memset', 'memcmp'}   # the tree's C runtime rows, used by every module


def load_build():
    spec = importlib.util.spec_from_file_location('target_check_build', FW/'build.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run(cmd):
    return subprocess.run([str(c) for c in cmd], check=True, capture_output=True, text=True).stdout


def nm_sizes(llvm, elf):
    """{name: (value, size, type letter)} of defined symbols."""
    out = {}
    for line in run([llvm/'llvm-nm', '-S', '--defined-only', elf]).splitlines():
        parts = line.split()
        if len(parts) == 4:
            out.setdefault(parts[3], []).append((int(parts[0], 16), int(parts[1], 16), parts[2]))
    return out


def constants(code):
    """32-bit values a Thumb-2 body builds: movw/movt pairs to one register, and aligned literal words. Linear decode
    with a 4-byte step for 32-bit encodings; enough for -Os code of a few dozen instructions."""
    out, low, i = set(), {}, 0
    while i + 2 <= len(code):
        h1 = struct.unpack_from('<H', code, i)[0]
        if (h1 & 0xe000) == 0xe000 and (h1 & 0x1800) and i + 4 <= len(code):
            h2 = struct.unpack_from('<H', code, i + 2)[0]
            imm = ((h1 & 0xf) << 12) | ((h1 >> 10 & 1) << 11) | ((h2 >> 12 & 7) << 8) | (h2 & 0xff)
            rd = h2 >> 8 & 0xf
            if (h1 & 0xfbf0) == 0xf240:
                low[rd] = imm
            elif (h1 & 0xfbf0) == 0xf2c0 and rd in low:
                out.add(imm << 16 | low.pop(rd))
            i += 4
        else:
            i += 2
    out |= {struct.unpack_from('<I', code, j)[0] for j in range(0, len(code) - 3, 2)}
    return out


def link_once(build, llvm, lld, flags, out):
    out.mkdir()
    objects = []
    for rel in SOURCES:
        obj = out/(rel.replace('/', '-') + '.o')
        run([llvm/'clang', *flags, '-c', FW/'src'/rel, '-o', obj])
        objects.append(obj)
    table = out/'table.S'
    table.write_text('.section .rodata.br_image,"a",%%progbits\n.balign 4\n.global br_image_table\n'
                     'br_image_table:\n.space %d\n' % build.RECOVERY_TABLE_BYTES)
    run([llvm/'clang', *flags, '-c', table, '-o', out/'table.o'])
    elf = out/'check.elf'
    run([lld, '-T', FW/'link.ld', '--entry=rw_worker_entry', *objects, out/'table.o', '-o', elf])
    undefined = run([llvm/'llvm-nm', '-u', elf]).strip()
    assert not undefined, 'undefined symbols: ' + undefined
    called = set()
    for obj in objects:
        called |= {line.split()[-1] for line in run([llvm/'llvm-nm', '-u', obj]).splitlines() if line.strip()}
    return elf, objects, called


def check(build, llvm, lld, elf, called, ledger):
    linked = build.link_symbols()
    funcs = {n: int(r['address'], 16) for n, r in ledger['functions'].items()}
    by_address = {a: n for n, a in funcs.items()}
    defined_here = nm_sizes(llvm, elf)
    stock = sorted(n for n in called if n in linked)
    for name in stock:
        if name in SHARED:
            continue
        address = linked[name] & ~1
        assert funcs.get(name, by_address.get(address) and address) == address and address in by_address, \
            'stock call %s at %#x is not a ledger function' % (name, address)
    module = sorted(n for n in called if n not in linked)
    assert all(n in defined_here for n in module), 'unresolved module symbols: %s' % module
    data = elf.read_bytes()
    sections, rows = build.elf_symbols(data)
    entry = build.recovery_entry(sections, rows)
    row = next(r for r in rows if r[0] == 'rw_worker_entry')
    for why, planted in (('an alias', rows + [('folded', *row[1:])]),
                         ('a static function at the address', rows + [('folded', row[1], 0, *row[3:])]),
                         ('a second definition', rows + [row]),
                         ('no definition', [r for r in rows if r is not row])):
        try:
            build.recovery_entry(sections, planted)
        except AssertionError:
            continue
        raise AssertionError('recovery_entry accepted ' + why)
    assert '--icf' not in (FW/'build.py').read_text(), 'build.py links with --icf'
    # file offset of a .text address: from the section header of .text
    shoff = struct.unpack_from('<I', data, 0x20)[0]
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x2e)
    headers = [struct.unpack_from('<10I', data, shoff + i * shentsize) for i in range(shnum)]
    names = [data[headers[shstrndx][4] + h[0]:data.index(b'\0', headers[shstrndx][4] + h[0])].decode() for h in headers]
    text = headers[names.index('.text')]
    def body(name):
        (value, size, _), = defined_here[name]
        at = text[4] + (value & ~1) - text[3]
        return data[at:at + size]
    ro = headers[names.index('.rodata')]
    def rodata_word(address):
        at = address - ro[3]
        return struct.unpack_from('<I', data, ro[4] + at)[0] if 0 <= at <= ro[5] - 4 else None
    for name in ('brt_walk', 'brt_spawn'):
        consts = constants(body(name))
        assert entry in consts or any(rodata_word(c) == entry for c in consts), \
            '%s does not use rw_worker_entry|1 (%#x)' % (name, entry)
    # the masked handler: a few instructions, no call of any kind
    handler = body('seen')
    halves = struct.unpack('<%dH' % (len(handler) // 2), handler)
    assert len(handler) <= 20 and not any((h & 0xf800) == 0xf000 or (h & 0xff87) == 0x4780 for h in halves), \
        'the walk handler calls out or grew: %s' % handler.hex()
    assert entry & 1, 'rw_worker_entry without its Thumb bit'
    text_size, rodata_size = sections['.text'][1], sections['.rodata'][1]
    return {'entry': entry, 'stock': stock, 'text': text_size, 'rodata': rodata_size - build.RECOVERY_TABLE_BYTES}


def main(argv):
    scratch = Path(argv[1])
    llvm = Path(argv[2]) if len(argv) > 2 else Path('/opt/homebrew/opt/llvm/bin')
    lld = llvm/'ld.lld' if (llvm/'ld.lld').exists() else Path(shutil.which('ld.lld') or 'ld.lld')
    assert scratch.is_dir() and not any(scratch.iterdir()), 'give an empty scratch directory'
    build = load_build()
    ledger = json.loads((FW.parent/'firmware-research'/'recovery-10722'/'abi.json').read_text())
    spec = build.load_spec()
    flags = build.compile_flags(spec)
    release = [f for f in flags if not re.match(r'-DTIO_(EMU_ONLY|RELEASE_LABEL)=', f)]
    assert len(release) == len(flags) - 1 - build.emu_only(spec), 'the release label, and the emulator define in an emuOnly tree only'
    for label, profile in (('emu', flags), ('release', release)):
        elf, objects, called = link_once(build, llvm, lld, profile, scratch/label)
        r = check(build, llvm, lld, elf, called, ledger)
        print('PASS target build (%s profile): rw_worker_entry %#x unique and not folded, walk and spawn hold it; '
              '%d stock calls all ledger rows' % (label, r['entry'], len(r['stock'])))
        print('SIZE %s: .text %d + .rodata %d bytes without the 8416-byte table = %d' % (
            label, r['text'], r['rodata'], r['text'] + r['rodata']))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
